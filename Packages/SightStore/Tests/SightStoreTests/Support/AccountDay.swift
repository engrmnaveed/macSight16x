// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore

/// Ten made-up minutes on a Mac that two people have a login on, drawn from a seed: agents that begin and end, what
/// the person's connect to, and Sight stopping and starting again. It is lived with the agents of the other login or
/// without them, and nothing else differs between the two.
struct AccountDay {
    struct Agent {
        let root: SessionRoot
        let opens: Double
        let ends: Double
        /// Whom it is said to run as, and when it is said to run in the other login, if it does.
        var owner = Observed<UInt32>.known(501)
        var theirsFrom: Double?
        /// The agent it was started inside, by its place in the day.
        var outer: Int?

        var isTheirs: Bool {
            theirsFrom != nil
        }

        /// Whether the store had a row of it before anybody knew whose it is.
        var isKnownLate: Bool {
            theirsFrom.map { $0 > opens + 2 * AccountDay.commit } ?? false
        }

        func runs(at now: Double) -> Bool {
            opens <= now && now < ends
        }

        func owner(at now: Double) -> Observed<UInt32> {
            theirsFrom.map { $0 <= now } ?? false ? .known(502) : owner
        }
    }

    private static let look = 5.0
    private static let commit = 15.0
    private static let length = 600.0
    /// How long Sight is off when it stops.
    private static let off = 30.0

    let agents: [Agent]
    let stops: [(at: Double, isOrderly: Bool)]
    private let flows: [(flow: PipelineFlow, end: Double)]
    private let programs: [PipelineProgram]

    init(seed: UInt64) {
        var random = SeededGenerator(state: seed)
        var agents: [Agent] = []
        for number in 0 ..< 12 {
            agents.append(Self.agent(number, after: agents, &random))
        }
        self.agents = agents
        let stops = (0 ..< Int.random(in: 0 ... 2, using: &random)).map { number in
            let time = 150 + 200 * number + 5 * Int.random(in: 0 ..< 20, using: &random)
            return (at: Double(time), isOrderly: Bool.random(using: &random))
        }
        self.stops = stops
        // Each of the person's has a tool that connects. None is open while Sight is off.
        var programs: [PipelineProgram] = []
        var flows: [(flow: PipelineFlow, end: Double)] = []
        for (number, agent) in agents.enumerated() where !agent.isTheirs {
            var tool = PipelineProgram.tool(Int32(100 + number))
            tool.session = agent.root
            programs.append(tool)
            let start = min(agent.opens + Double.random(in: 5 ... 40, using: &random), agent.ends)
            let end = start + Double.random(in: 6 ... 60, using: &random)
            if stops.allSatisfy({ end < $0.at || start > $0.at + Self.off }) {
                flows.append((PipelineFlow(1 + number, tool, at: start), end))
            }
        }
        (self.programs, self.flows) = (programs, flows)
    }

    /// One in three is the other login's. Of those, some are known as such at once and some late.
    private static func agent(_ number: Int, after others: [Agent], _ random: inout SeededGenerator) -> Agent {
        let opens = Double.random(in: 0 ... 400, using: &random)
        var ends = opens + Double.random(in: 30 ... 300, using: &random)
        let owners: [Observed<UInt32>] = [.known(0), .known(501), .unknown(.notReported)]
        let before = owners.randomElement(using: &random)
        var theirsFrom: Double?
        let isLate = Bool.random(using: &random)
        if number.isMultiple(of: 3) {
            theirsFrom = isLate ? opens + Double.random(in: 1 ... 120, using: &random) : opens
            // It runs on for longer than Sight is ever off, so it is said whose it is.
            ends = max(ends, opens + 200)
        }
        // An agent that both have, and one that only the other has.
        let agent = number.isMultiple(of: 3) && isLate ? "their-agent" : "example-agent"
        var made = Agent(
            root: Made.root(Int32(3000 + number), agent: agent), opens: opens, ends: ends, theirsFrom: theirsFrom
        )
        made.owner = before ?? made.owner
        let around = others.indices.filter { others[$0].runs(at: opens) }
        if Bool.random(using: &random) {
            made.outer = around.randomElement(using: &random)
        }
        return made
    }

    // MARK: - Living it

    /// What the store has at the end of the day.
    func stored(withTheirs: Bool) async throws -> StoredFlows {
        let flows = try await FlowsDatabase.make(withGraph: false)
        // Held to the end: the file is closed with it.
        defer { withExtendedLifetime(flows) {} }
        var life = Life(self, withTheirs, over: flows, at: 0)
        await life.start()
        var stops = stops[...]
        while life.bench.now < Self.length + 200 {
            if let stop = stops.first, stop.at <= life.bench.now {
                stops.removeFirst()
                if stop.isOrderly {
                    _ = await life.bench.quit()
                } else {
                    await life.bench.commit()
                }
                life = Life(self, withTheirs, over: flows, at: life.bench.now + Self.off)
                await life.start()
            }
            await life.look()
        }
        await life.bench.commit()
        return try await StoredFlows(flows.database)
    }

    /// Sight from a start to its stop, and what its session engine said of each agent that runs.
    private struct Life {
        let day: AccountDay
        let withTheirs: Bool
        let started: Double
        var bench: StoreBench
        var told: [Int: (owner: Observed<UInt32>, firstSeen: Double)] = [:]
        var open: Set<Int> = []

        init(_ day: AccountDay, _ withTheirs: Bool, over flows: FlowsDatabase, at now: Double) {
            (self.day, self.withTheirs, started) = (day, withTheirs, now)
            let store = FlowStore(database: flows.database, clock: HandClock())
            bench = StoreBench(store, day.programs, at: now)
        }

        mutating func start() async {
            let running = day.agents.indices.filter { day.agents[$0].runs(at: bench.now) }
            let sessions = running.compactMap { tell($0) }.sorted { $0.chain.sessions.count < $1.chain.sessions.count }
            await bench.subscribe(sessions: sessions)
        }

        mutating func look() async {
            await bench.pass(AccountDay.look)
            let (now, time) = (bench.now, StoreBench.streamTime(bench.now))
            for (number, agent) in day.agents.enumerated() {
                let owner = told[number]?.owner
                guard agent.runs(at: now) else {
                    if owner != nil, let session = tell(number, isOver: true) {
                        bench.core.take(.ended(session, at: time), at: bench.moment)
                    }
                    told[number] = nil
                    continue
                }
                guard owner != agent.owner(at: now), let session = tell(number) else { continue }
                bench.core.take(
                    owner == nil ? .opened(session, at: time) : .changed(session, at: time), at: bench.moment
                )
            }
            for (number, (flow, end)) in day.flows.enumerated() where flow.firstSeen > started {
                if !open.contains(number), flow.firstSeen <= now, end > now {
                    open.insert(number)
                    bench.send(.appeared(flow.record(lastSeen: now)), of: flow)
                } else if open.contains(number), end <= now {
                    open.remove(number)
                    bench.send(.ended(flow.record(lastSeen: now - AccountDay.look, end: now)), of: flow)
                }
            }
            await bench.endLook()
        }

        /// The engine's word on an agent, or nothing where this day has none of the other login's.
        private mutating func tell(_ number: Int, isOver: Bool = false) -> AgentSession? {
            let (agent, now) = (day.agents[number], bench.now)
            guard withTheirs || !agent.isTheirs else { return nil }
            let firstSeen = told[number]?.firstSeen ?? now
            let owner = isOver ? told[number]?.owner ?? agent.owner : agent.owner(at: now)
            told[number] = (owner, firstSeen)
            var session = AgentSession(
                root: agent.root,
                agent: nil,
                registry: RegistryIdentity(sequence: 1, digest: RegistryDigest(bytes: Array(repeating: 1, count: 32))!),
                rootProgram: PipelineProgram.agentProgram,
                chain: chain(of: agent),
                replaced: nil,
                rootNowIn: nil,
                strength: .observed,
                firstSeen: StoreBench.streamTime(firstSeen),
                firstSeenIsStart: false,
                host: .launchd,
                project: SessionProject(),
                projectID: nil,
                life: isOver ? .ended(stillRunning: 0) : .running(heldOpenBy: .root),
                end: isOver ? AgentSession.End(
                    lastSeen: StoreBench.streamTime(max(firstSeen, now - AccountDay.look)),
                    foundGone: StoreBench.streamTime(now),
                    isExact: false
                ) : nil,
                activity: SessionActivity(covering: [.process]),
                counts: AgentSession.Counts()
            )
            session.owner = owner
            return session
        }

        /// What an agent was started inside. One that was over before Sight started is not known, and without the other
        /// login's agents all that is known of one that was started inside theirs is that something is missing.
        private func chain(of agent: Agent) -> SessionChain {
            guard let outer = agent.outer.map({ day.agents[$0] }) else { return .none }
            guard outer.ends > started, withTheirs || !outer.isTheirs else { return .notKnown }
            return SessionChain(sessions: [outer.root], leftOut: 0, isComplete: !outer.isTheirs)
        }
    }
}
