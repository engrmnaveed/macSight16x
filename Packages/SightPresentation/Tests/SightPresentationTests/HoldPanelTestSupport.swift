// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightNet
import SightPolicy
@testable import SightPresentation
import Testing

/// Who holds the flows the panel's tests ask about, and where they go. A prompt can only come from a queue.
enum Held {
    static let project = ProjectID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000a01") ?? UUID())
    static let agent = AgentKey(rawValue: "claude-code")
    static let host = "files.drop.example"

    static func session(_ pid: Int32 = 4242) throws -> FlowActor {
        let root = SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000),
            agent: agent,
            rule: .codeSignature
        )
        return try .session(FlowSession(root: root, kind: .agent, chain: .none, project: .known(project)))
    }

    /// An app, which passes when nobody answers.
    static func app() throws -> FlowActor {
        try .app(signature: AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.app"))
    }

    static func destination(_ host: String, port: UInt16) -> FlowDestination {
        FlowDestination(
            names: [ObservedHostName(name: ObservedString(host), source: .flow)],
            remote: .known(Endpoint(address: .ipv4(203, 0, 113, 9), port: port)),
            direction: .known(.outbound)
        )
    }

    /// A flow the policy holds, by the session or the actor given.
    static func flow(
        _ id: ConnectionID,
        by actor: FlowActor? = nil,
        to host: String = host,
        port: UInt16 = 443,
        amount: HoldAmount = .atStart,
        at moment: HoldMoment
    ) throws -> HeldFlow {
        try HeldFlow(
            flow: id,
            key: FlowKey(
                actor: actor ?? session(),
                destination: destination(host, port: port),
                transport: .tcp,
                historyIsNotKept: false,
                isOtherAccount: false
            ),
            process: .known(ProcessKey(pid: 77, startMicroseconds: 1_796_000_000_000_000)),
            isOtherAccount: false,
            isBrowser: false,
            reason: .scored,
            rule: nil,
            amount: amount,
            paused: moment
        )
    }

    /// The sample day's hold queue and what its policy is compiled with, for the changes an answer makes.
    static let review: DemoReview? = try? {
        let scenario = ActivityDemoTests.scenario
        guard let registry = ActivityDemoTests.registry,
              let identity = DataIdentity(sequence: UInt64(registry.sequence), digest: Array(repeating: 1, count: 32))
        else { return nil }
        let activity = try DemoActivity(scenario: scenario, suffixes: ActivityDemoTests.suffixes, registry: registry)
        return try DemoReview(
            scenario: scenario,
            activity: activity,
            policy: DemoPolicy(scenario: scenario, activity: activity),
            registry: registry,
            registryIdentity: identity
        )
    }()

    static let admitted: AdmittedPolicy? = try? {
        let scenario = ActivityDemoTests.scenario
        guard let registry = ActivityDemoTests.registry else { return nil }
        let activity = try DemoActivity(scenario: scenario, suffixes: ActivityDemoTests.suffixes, registry: registry)
        return try DemoPolicy(scenario: scenario, activity: activity).admitted
    }()

    static func compiler() throws -> PolicyCompiler {
        try #require(review, "the sample day's review was refused").compiler
    }

    /// A compiler that knows a service, "example-drop", at `host`, where the sample day's knows none: an entry added
    /// for that host is for the whole service with this one, and for one host with that.
    static func compilerWithService() throws -> PolicyCompiler {
        let file = """
        {"schema":1,"kind":"destinations","sequence":2,"updated":"2026-12-03","services":[\
        {"key":"example-drop","name":"Example Drop","owner":"Example Drop","category":"content-delivery",\
        "description":"Keeps files for others to fetch.","domains":["drop.example"],"sharedDomains":[],\
        "sources":["https://sources.example/demo"]}]}
        """
        let sample = try compiler()
        return try PolicyCompiler(
            registry: sample.registry,
            registryIdentity: sample.registryIdentity,
            knowledgeBase: DestinationKnowledgeBase(decoding: Array(file.utf8), suffixes: sample.suffixes),
            knowledgeBaseDigest: [UInt8](repeating: 2, count: 32)
        )
    }
}

/// Clicks that are handled as they are made. `HoldPromptFeedSecondTests` has those that are handled late.
extension HoldPanel {
    mutating func press(
        _ choice: HoldChoice,
        adding target: AnswerTarget? = nil,
        on hold: HoldID,
        at now: Int64
    ) -> PromptAnswer? {
        press(choice, adding: target, on: hold, made: now, at: now)
    }

    func pressPause(on hold: HoldID, at now: Int64) -> ActorRef? {
        pressPause(on: hold, made: now)
    }
}

/// A queue, the panel that shows it, and a clock moved by hand. Every call that changes the queue tells the panel, as
/// the app does, and gives what the panel says the window is to do. What the panel holds is drawn at once.
struct PanelBench {
    static let second = PolicyTime.microsecondsPerSecond

    private(set) var now = HoldMoment(steady: 5_000_000_000, wall: PolicyTime(microseconds: 1_796_000_000_000_000))
    var queue: HoldQueue
    var panel = HoldPanel() {
        didSet {
            if panel.awaitsDrawing {
                panel.drew(at: now.steady)
            }
        }
    }

    private var made = 0

    init(settings: PolicySettings = .standard, sight: PromptSight = .inSight) {
        queue = HoldQueue(settings: settings, sight: sight)
    }

    mutating func id() -> UUID {
        made += 1
        return UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012x", made)) ?? UUID()
    }

    /// The hold on the panel.
    var prompt: HoldPrompt {
        get throws {
            guard case let .hold(prompt)? = panel.content else {
                Issue.record("the panel shows no hold")
                throw PanelBenchFailure.noHold
            }
            return prompt
        }
    }

    // MARK: Time

    /// Moves the clock and nothing else: the queue ends nothing by itself.
    mutating func wait(microseconds: Int64) {
        now = HoldMoment(steady: now.steady + microseconds, wall: now.wall.adding(microseconds: microseconds))
    }

    mutating func wait(seconds: Int64 = 1) {
        wait(microseconds: seconds * Self.second)
    }

    /// Ends what is due, as whoever decides does.
    mutating func endDue() -> HoldPanel.Change? {
        let ends = queue.advance(to: now)
        return panel.follow(queue, ends: ends, at: now.steady)
    }

    // MARK: Flows

    @discardableResult
    mutating func hold(
        _ actor: FlowActor? = nil,
        to host: String = Held.host,
        port: UInt16 = 443,
        amount: HoldAmount = .atStart
    ) throws -> (flow: ConnectionID, change: HoldPanel.Change?) {
        let flow = ConnectionID(rawValue: id())
        let held = try Held.flow(flow, by: actor, to: host, port: port, amount: amount, at: now)
        let ends = queue.hold(held, newHold: HoldID(rawValue: id())).ends
        return (flow, panel.follow(queue, ends: ends, at: now.steady))
    }

    @discardableResult
    mutating func close(_ flow: ConnectionID) -> HoldPanel.Change? {
        let ends = queue.flowClosed(flow, at: now)
        return panel.follow(queue, ends: ends, at: now.steady)
    }

    @discardableResult
    mutating func setSight(_ sight: PromptSight) -> HoldPanel.Change? {
        let ends = queue.setSight(sight, at: now)
        return panel.follow(queue, ends: ends, at: now.steady)
    }

    // MARK: Answers

    /// A click on the control of the hold on the panel.
    mutating func press(_ choice: HoldChoice) throws -> PromptAnswer? {
        try panel.press(choice, adding: Self.target(of: choice, on: prompt), on: prompt.hold, at: now.steady)
    }

    /// What the step for the scope names on a prompt, for an Add to scope alone.
    static func target(of choice: HoldChoice, on prompt: HoldPrompt?) throws -> AnswerTarget? {
        try choice == .addToScope ? prompt?.reach(of: .addToScope, with: Held.compiler()) : nil
    }

    /// The program opens another connection to the same place and closes it, turn by turn, with the same time before
    /// each. The panel is told of each change and of the time, as the window's own timer tells it.
    mutating func keepChanging(_ times: Int, every microseconds: Int64) throws {
        var open: ConnectionID?
        for _ in 0 ..< times {
            wait(microseconds: microseconds)
            _ = panel.advance(to: now.steady)
            if let flow = open {
                close(flow)
                open = nil
            } else {
                open = try hold().flow
            }
        }
    }

    mutating func setAddingToScope(_ isAdding: Bool) throws -> HoldPanel.Change? {
        try panel.setAddingToScope(isAdding, on: prompt.hold)
    }

    /// What the queue replies to an answer now. The panel is not told yet.
    mutating func resolve(_ answer: PromptAnswer) throws -> HoldReply {
        let resolution: HoldResolution.Answer
        switch answer.choice {
        case .keepStopped: resolution = .keepStopped
        case .allowOnce: resolution = .allowOnce(answer.prompt.flows)
        case .addToScope: resolution = .addToScope
        case .allowForSession:
            let change = try answer.prompt.change(
                for: .allowForSession, at: now.wall, with: Held.compiler(), startingFrom: .custom
            ) { UUID() }
            guard case let .grant(grant)? = change else { throw PanelBenchFailure.noGrant }
            resolution = .allowForSession(grant)
        }
        return queue.resolve(
            HoldResolution(answer.prompt, answer: resolution), at: now, newHold: HoldID(rawValue: id())
        )
    }

    /// Tells the panel what came of an answer, with every change that was not to stand taken back unless said
    /// otherwise.
    mutating func tell(
        _ answer: PromptAnswer,
        _ outcome: HoldAnswering.Outcome,
        mustSendAgain: Bool = false
    ) -> HoldPanel.Change? {
        guard let policy = Held.admitted else {
            Issue.record("the sample policy was refused")
            return nil
        }
        let result = HoldAnswering.Result(outcome: outcome, policy: policy, mustSendAgain: mustSendAgain)
        return panel.answered(answer, result, queue, at: now.steady)
    }
}

enum PanelBenchFailure: Error {
    case noHold
    case noGrant
}
