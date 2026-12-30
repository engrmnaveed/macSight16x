// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The pipeline's core on a bench: a clock moved by hand, processes made up, and the store a plain model. It does what
/// `FlowPipeline` does with its tasks, one thing after the other, and holds the core to its caps after every step.
struct CoreBench {
    /// Store time less stream time, so that a time not moved into store time shows.
    static let offset = 5000.0

    /// A moment on the providers' clock, given in seconds of the pipeline's clock.
    static func streamTime(_ seconds: Double) -> Date {
        Fixture.time(seconds - offset)
    }

    var core: FlowCore
    var sink = SinkModel()
    var processes: [ProcessKey: MadeProcess] = [:]
    /// The session seam to ask in place of the made-up processes, in a world that has a real one.
    var seam: SessionSeam<ToldRecognizer>?
    /// The latest answer that seam gave for each process, and the list of browsers in use then.
    private(set) var answers: [ProcessKey: (answer: FlowAnswer, browsers: BrowserList)] = [:]
    /// Those it had given when the store took each batch.
    private(set) var answersOfBatches: [[ProcessKey: (answer: FlowAnswer, browsers: BrowserList)]] = []
    /// The pipeline's clock.
    private(set) var elapsed: Duration
    /// What each provider says of itself when asked.
    var capabilities: [ConnectionProviderID: ProviderCapabilities]
    var status = FlowSourceStatus(
        state: .looking, processesOverLimit: .known(0), watchLimited: nil, lookLimited: nil
    )
    /// Whether the store answers. While it does not, a step stays under way.
    var storeAnswers = true
    private(set) var stepUnderWay: FlowStep?
    /// The processes the core was told the signature of, when it names a browser.
    private var shown: Set<ProcessKey> = []
    /// The connections whose far ends may not be stored in the end (`noteWaiting`).
    var mustBeTakenBack: Set<ConnectionID> = []

    init(
        _ sources: [ProviderCapabilities] = [.sampling],
        browsers: BrowserList = MadeProcess.browsers,
        limits: FlowLimits = FlowLimits(),
        sink: SinkModel = SinkModel(),
        appStarted: Double? = nil,
        at now: Double = 0
    ) {
        elapsed = .seconds(now)
        self.sink = sink
        capabilities = Dictionary(uniqueKeysWithValues: sources.map { ($0.provider, $0) })
        core = FlowCore(
            sources: sources.map(\.provider),
            sessions: .sampling,
            personUserID: 501,
            browsers: browsers,
            agents: FlowAgents([(Fixture.agentKey, FlowAgent(kind: .agent, name: ObservedString("Example Agent")))]),
            limits: limits,
            appStarted: appStarted.map(Fixture.time),
            at: FlowMoment(elapsed: .seconds(now), store: Fixture.time(now))
        )
    }

    /// The pipeline's clock, in seconds.
    var now: Double {
        elapsed / .seconds(1)
    }

    var moment: FlowMoment {
        FlowMoment(elapsed: elapsed, store: Fixture.time(now))
    }

    /// Adds processes to the world.
    mutating func add(_ made: MadeProcess...) {
        for process in made {
            processes[process.key] = process
        }
    }

    // MARK: - The streams

    /// Subscribes to a provider and sends its opening.
    mutating func subscribe(_ source: ConnectionProviderID = .sampling, _ records: [ObservedConnection] = []) {
        begin(source)
        for record in records {
            send(.appeared(record), from: source)
        }
        if capabilities[source]?.interval != nil {
            send(.lookedAt(Self.streamTime(now)), from: source)
        }
        send(.resynchronized, from: source)
        tick()
    }

    /// Subscribes to a provider and sends nothing.
    mutating func begin(_ source: ConnectionProviderID = .sampling) {
        guard let capabilities = capabilities[source] else { return }
        core.subscribed(to: source, capabilities, streamTime: Self.streamTime(now), at: moment)
    }

    /// Subscribes to the session feed and sends its opening.
    mutating func subscribeToSessions(_ sessions: [AgentSession] = []) {
        core.subscribedToSessions(streamTime: Self.streamTime(now), at: moment)
        for session in sessions {
            tell(.opened(session, at: Self.streamTime(now)))
        }
        tell(.resynchronized)
    }

    /// Sends one event of a provider.
    mutating func send(_ event: ConnectionEvent, from source: ConnectionProviderID = .sampling) {
        core.take(event, from: source, at: moment)
        checkCaps()
    }

    /// Sends one event of the session feed.
    mutating func tell(_ event: SessionEvent) {
        core.take(event, at: moment)
        checkCaps()
    }

    /// One look of the sampling provider, at the clock's time: some events, and the look's end.
    mutating func look(_ events: ConnectionEvent...) {
        for event in events {
            send(event)
        }
        send(.lookedAt(Self.streamTime(now)))
        tick()
    }

    // MARK: - Time

    /// Moves the clock on, stopping at every moment something is due.
    mutating func pass(_ seconds: Double) {
        let end = elapsed + .seconds(seconds)
        tick()
        while core.nextDue > elapsed, core.nextDue <= end {
            elapsed = core.nextDue
            tick()
        }
        elapsed = end
        tick()
    }

    /// Does everything that is due now: the asking, the counts and the store's steps.
    mutating func tick() {
        core.settle(at: moment)
        checkCaps()
        while let process = core.takeAsk(at: moment) {
            let answer = seam.map { FlowAnswer(of: process, from: $0) }
                ?? processes[process]?.answer(at: now) ?? .notYet
            answers[process] = seam == nil ? nil : (answer, core.browsers)
            if processes[process]?.isRenamed == true, answer.records.first?.signing.isKnown == true {
                shown.insert(process)
                if core.browsers.signatures == MadeProcess.browsers.signatures {
                    noteWaiting(of: process)
                }
            }
            core.take(answer, of: process, at: moment)
            checkCaps()
        }
        if core.isPollDue {
            for source in core.takePoll() {
                capabilities[source].map { core.take($0, status, from: source, at: moment) }
                checkCaps()
            }
        }
        takeSteps()
    }

    /// Writes all that waits, as at the next commit, whatever the clock says.
    mutating func commit() {
        core.settle(at: moment)
        core.isCommitDue = true
        takeSteps()
    }

    /// The store answers the step under way, and then takes the next ones.
    mutating func answerStore() {
        storeAnswers = true
        if let step = stepUnderWay {
            stepUnderWay = nil
            finish(step)
        }
        takeSteps()
    }

    mutating func takeSteps() {
        while stepUnderWay == nil, let step = core.nextStep(at: moment) {
            checkCaps()
            checkOpenings(step)
            if storeAnswers {
                finish(step)
            } else {
                stepUnderWay = step
            }
        }
    }

    private mutating func finish(_ step: FlowStep) {
        core.finish(step, sink.take(step), at: moment)
        if seam != nil, answersOfBatches.count < sink.batches.count {
            answersOfBatches.append(answers)
        }
        checkCaps()
    }

    /// Sight quits, orderly.
    mutating func quit() {
        core.quit(at: moment)
        takeSteps()
        core.countUnsettled()
    }

    /// Sight stops with no notice and starts again after a while, on the same store, which may take some more to open.
    mutating func crash(for seconds: Double = 30, opening: Double = 0) {
        var next = CoreBench(
            capabilities.values.sorted { $0.provider.rawValue < $1.provider.rawValue },
            browsers: core.browsers,
            limits: core.limits,
            sink: sink,
            appStarted: now + seconds,
            at: now + seconds + opening
        )
        next.processes = processes
        next.status = status
        self = next
    }

    // MARK: - The caps

    /// The ticket's caps, held to after every step.
    func checkCaps(_ location: SourceLocation = #_sourceLocation) {
        let limits = core.limits
        // Only what takes a far end back may be over the limit: it never waits, and each connection has one at most.
        let over = core.room >= 0 ? 0 : core.queue.items.filter(\.takesBackFarEnd).count
        #expect(core.queue.items.count <= limits.queue + over, sourceLocation: location)
        #expect(core.room + over >= 0, sourceLocation: location)
        if core.ended.count > limits.ended {
            // The bound is for those that are written whole: none is let go of while something of it waits.
            let waiting = core.queue.connections
            let written = core.ended.flows.count { !waiting.contains($0.connection) }
            #expect(written <= limits.ended, sourceLocation: location)
        }
        #expect(core.waiting.count <= limits.held, sourceLocation: location)
        #expect(core.exitChecks.count <= limits.held, sourceLocation: location)
        #expect(core.tail.endedCount <= limits.recentFarEnds, sourceLocation: location)
        for (source, lane) in core.lanes {
            #expect(core.open.count(of: source) <= ProviderStream.openRecordLimit, sourceLocation: location)
            #expect(lane.erased.count <= ProviderStream.openRecordLimit, sourceLocation: location)
            #expect(lane.coverage.count <= limits.coverageMinutes, sourceLocation: location)
        }
    }

    /// No first record handed to the store says where a renamed copy of a browser went, from the moment the core was
    /// told whose it is. What the final answer gave to an agent's session is the agent's.
    private func checkOpenings(_ step: FlowStep) {
        guard case let .write(batch) = step, core.browsers.signatures == MadeProcess.browsers.signatures else { return }
        let late = batch.changes.filter { change in
            guard case let .opened(opening) = change, !opening.facts.isFarEndNotKept,
                  opening.attribution.actor.key.kind != .registryAgent
                  || opening.attribution.joinFlags.contains(.provisional)
            else { return false }
            return opening.facts.process.value.map(shown.contains) == true
        }
        #expect(late.isEmpty, "a browser's far end was handed to the store")
    }

    // MARK: - What the store holds

    /// The one row of a connection, or `nil` when the store has none.
    func row(_ flow: MadeFlow) -> SinkModel.Row? {
        sink.rows[flow.id]
    }

    /// Whether a connection is stored with where it goes.
    func isFarEndKept(_ flow: MadeFlow) -> Bool? {
        row(flow).map { !$0.facts.isFarEndNotKept }
    }

    /// How far the store says the latest run of a provider was read, in seconds of the pipeline's clock.
    func readThrough(_ source: ConnectionProviderID = .sampling) -> Double? {
        let run = sink.runs.filter { $0.value.source == source }.keys.max { $0.rawValue < $1.rawValue }
        return run.flatMap { sink.progress[$0] }.map { $0.readThrough.timeIntervalSince(Fixture.time(0)) }
    }
}

/// A made-up connection as a provider reports it, with its times in seconds of the pipeline's clock.
struct MadeFlow {
    var number: Int
    var process: ProcessKey?
    var source = ConnectionProviderID.sampling
    var firstSeen: Double
    var remote: Observed<Endpoint>

    init(_ number: Int, _ process: MadeProcess?, at firstSeen: Double = 0, source: ConnectionProviderID = .sampling) {
        self.number = number
        self.process = process?.key
        self.firstSeen = firstSeen
        self.source = source
        remote = .known(Fixture.endpoint(.ipv4(203, 0, 113, UInt8(number % 250)), 443))
    }

    var id: ConnectionID {
        let bytes = withUnsafeBytes(of: UInt32(number).bigEndian) { Array($0) }
        return ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, bytes[0], bytes[1], bytes[2], bytes[3]
        )))
    }

    /// Its record at a moment.
    func record(
        lastSeen: Double? = nil,
        bytes: UInt64 = 0,
        sighted: Bool = true,
        end: Double? = nil
    ) -> ObservedConnection {
        let hasLooks = source == .sampling
        return ObservedConnection(
            id: id,
            source: source,
            process: process.map { .known($0) } ?? .unknown(.notReported),
            transport: .tcp,
            local: .known(Endpoint(address: .ipv4(192, 0, 2, 10), port: 51000)),
            remote: remote,
            direction: .known(.outbound),
            hostName: hasLooks ? .unknown(.notCovered) : .unknown(.notReported),
            bytes: hasLooks ? .unknown(.notCovered) : .known(ByteCounts(sent: bytes, received: bytes)),
            firstSeen: CoreBench.streamTime(firstSeen),
            firstSeenIsStart: !hasLooks,
            lastSeen: CoreBench.streamTime(lastSeen ?? end ?? firstSeen),
            end: end.map { ConnectionEnd(time: CoreBench.streamTime($0), isExact: !hasLooks) },
            sighted: hasLooks ? sighted : nil
        )
    }
}
