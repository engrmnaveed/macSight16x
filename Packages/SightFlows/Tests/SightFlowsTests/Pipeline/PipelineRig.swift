// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Synchronization
import Testing

/// A clock the test moves by hand, as `FlowClock` reads it.
final class RigClock: Sendable {
    private struct Sleeper {
        let until: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var elapsed = Duration.zero
        var sleepers: [UUID: Sleeper] = [:]
    }

    private let state = Mutex(State())

    var elapsed: Duration {
        state.withLock(\.elapsed)
    }

    var seconds: Double {
        elapsed / .seconds(1)
    }

    /// The tasks that wait for a later time.
    var sleepers: Set<UUID> {
        state.withLock { Set($0.sleepers.keys) }
    }

    var flowClock: FlowClock {
        FlowClock(
            appStarted: Fixture.time(0),
            elapsed: { self.elapsed },
            storeTime: { Fixture.time(self.seconds) },
            sleep: { try await self.sleep(until: $0) }
        )
    }

    private func sleep(until: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let isDue = state.withLock { state in
                    guard until > state.elapsed else { return true }
                    state.sleepers[id] = Sleeper(until: until, continuation: continuation)
                    return false
                }
                if isDue {
                    continuation.resume()
                } else if Task.isCancelled {
                    cancel(id)
                }
            }
        } onCancel: {
            cancel(id)
        }
    }

    private func cancel(_ id: UUID) {
        state.withLock { $0.sleepers.removeValue(forKey: id) }?.continuation.resume(throwing: CancellationError())
    }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.elapsed += duration
            let elapsed = state.elapsed
            let due = state.sleepers.filter { $0.value.until <= elapsed }
            for id in due.keys {
                state.sleepers[id] = nil
            }
            return due
        }
        for sleeper in due.values {
            sleeper.continuation.resume()
        }
    }
}

/// A connection provider the test speaks for. Each subscription starts with the records then open and its marker.
final class RigProvider: ConnectionProvider {
    private struct State {
        var capabilities: ProviderCapabilities
        var streams: [ReadStream<ConnectionEvent>] = []
        var open: [ObservedConnection] = []
        /// Whether the latest stream was ended.
        var isEnded = false
    }

    private let state: Mutex<State>
    private let clock: RigClock

    init(_ capabilities: ProviderCapabilities, _ clock: RigClock) {
        state = Mutex(State(capabilities: capabilities))
        self.clock = clock
    }

    /// How often it was subscribed to.
    var subscriptions: Int {
        state.withLock(\.streams.count)
    }

    /// Whether the latest stream was ended, and not subscribed to again.
    var isEnded: Bool {
        state.withLock(\.isEnded)
    }

    /// Whether every event sent on the latest subscription was taken.
    var isRead: Bool {
        state.withLock { $0.streams.last?.isRead ?? false }
    }

    func capabilities() async -> ProviderCapabilities {
        state.withLock(\.capabilities)
    }

    func setConnectionAttention(_: Attention) async {}

    func events() -> AsyncStream<ConnectionEvent> {
        let stream = ReadStream<ConnectionEvent>()
        let look = CoreBench.streamTime(clock.seconds)
        state.withLock { state in
            for record in state.open {
                stream.send(.appeared(record))
            }
            if state.capabilities.interval != nil {
                stream.send(.lookedAt(look))
            }
            stream.send(.resynchronized)
            state.streams.append(stream)
            state.isEnded = false
        }
        return stream.reading()
    }

    /// What the next subscription's opening restates.
    func setOpen(_ records: [ObservedConnection]) {
        state.withLock { $0.open = records }
    }

    /// Sends events on the latest subscription.
    func send(_ events: ConnectionEvent...) {
        state.withLock { state in
            for event in events {
                state.streams.last?.send(event)
            }
        }
    }

    /// Ends the latest subscription's stream.
    func endStream() {
        state.withLock { state in
            state.streams.last?.finish()
            state.isEnded = true
        }
    }
}

/// The session seam and the process records, from made-up processes.
final class RigSessions: SessionSource, FlowProcessSource {
    private let processes = Mutex<[ProcessKey: MadeProcess]>([:])
    /// What takes a process's place as soon as its records have been read once.
    private let successors = Mutex<[ProcessKey: MadeProcess]>([:])
    /// The process no answer comes for while it is held, and who waits for one.
    private let held = Mutex<(process: ProcessKey?, waiting: [CheckedContinuation<Void, Never>])>((nil, []))
    /// The latest subscription to the feed.
    private let feed = Mutex<ReadStream<SessionEvent>?>(nil)
    private let clock: RigClock

    init(_ clock: RigClock) {
        self.clock = clock
    }

    /// Whether every event of the feed was taken.
    var isRead: Bool {
        feed.withLock { $0?.isRead ?? false }
    }

    /// Whether someone waits for the answer that is held.
    var isAsked: Bool {
        held.withLock { !$0.waiting.isEmpty }
    }

    /// Being asked about a process does not come back until `release()`.
    func hold(_ process: ProcessKey) {
        held.withLock { $0.process = process }
    }

    func release() {
        let waiting = held.withLock { held in
            defer { held = (nil, []) }
            return held.waiting
        }
        waiting.forEach { $0.resume() }
    }

    /// A process runs another program right after its records are read for the first time.
    func replaceOnceRead(by made: MadeProcess) {
        successors.withLock { $0[made.key] = made }
    }

    func add(_ made: MadeProcess...) {
        processes.withLock { processes in
            for process in made {
                processes[process.key] = process
            }
        }
    }

    func events() -> AsyncStream<SessionEvent> {
        let stream = ReadStream<SessionEvent>()
        stream.send(.resynchronized)
        feed.withLock { $0 = stream }
        return stream.reading()
    }

    func snapshot() async -> SessionSnapshot {
        .empty
    }

    func attribution(of process: ProcessKey) async -> SessionAttribution {
        await withCheckedContinuation { continuation in
            let isHeld = held.withLock { held in
                guard held.process == process else { return false }
                held.waiting.append(continuation)
                return true
            }
            if !isHeld {
                continuation.resume()
            }
        }
        return answer(for: process).answer.map { .answered($0) } ?? .notYetSeen
    }

    func records(along process: ProcessKey) async -> [ObservedProcess] {
        let records = answer(for: process).records
        if let successor = successors.withLock({ $0.removeValue(forKey: process) }) {
            add(successor)
        }
        return records
    }

    private func answer(for process: ProcessKey) -> FlowAnswer {
        processes.withLock { $0[process] }?.answer(at: clock.seconds) ?? .notYet
    }
}

/// A pipeline with everything around it made up.
struct PipelineRig {
    let clock: RigClock
    let provider: RigProvider
    /// The made-up seam, which nothing asks when the rig was made over a real service.
    let sessions: RigSessions
    /// Whether the pipeline took every event of the session feed.
    let isFeedRead: @Sendable () async -> Bool
    let sink = RigSink()
    let pipeline: FlowPipeline

    init(limits: FlowLimits = FlowLimits(), _ processes: MadeProcess...) {
        let clock = RigClock()
        let sessions = RigSessions(clock)
        for process in processes {
            sessions.add(process)
        }
        self.init(clock, limits, sessions, over: sessions) { sessions.isRead }
    }

    /// The same over a real session service, whose one reader is the pipeline: the latest, when it subscribed again.
    init(over service: SessionService<ToldRecognizer>) {
        let clock = RigClock()
        self.init(clock, FlowLimits(), RigSessions(clock), over: service) {
            let readers = await service.nextReader
            guard readers > 0 else { return false }
            return await service.waitingTasks(of: readers - 1) == 1
        }
    }

    private init(
        _ clock: RigClock,
        _ limits: FlowLimits,
        _ sessions: RigSessions,
        over seam: some SessionSource & FlowProcessSource,
        isFeedRead: @escaping @Sendable () async -> Bool
    ) {
        self.clock = clock
        self.sessions = sessions
        self.isFeedRead = isFeedRead
        provider = RigProvider(.sampling, clock)
        let streamTime = { @Sendable in CoreBench.streamTime(clock.seconds) }
        pipeline = FlowPipeline(
            sources: [FlowSource(id: .sampling, provider: provider, streamTime: streamTime) {
                FlowSourceStatus(state: .looking, processesOverLimit: .known(0), watchLimited: nil, lookLimited: nil)
            }],
            sessions: FlowSessionFeed(
                id: .sampling, sessions: seam, processes: seam, streamTime: streamTime
            ),
            sink: sink,
            clock: clock.flowClock,
            core: FlowCore(
                sources: [.sampling],
                sessions: .sampling,
                personUserID: 501,
                browsers: MadeProcess.browsers,
                agents: .none,
                limits: limits,
                at: clock.flowClock.moment
            )
        )
    }
}
