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

    var flowClock: FlowClock {
        FlowClock(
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
        var streams: [AsyncStream<ConnectionEvent>.Continuation] = []
        var open: [ObservedConnection] = []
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

    func capabilities() async -> ProviderCapabilities {
        state.withLock(\.capabilities)
    }

    func setConnectionAttention(_: Attention) async {}

    func events() -> AsyncStream<ConnectionEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ConnectionEvent.self)
        let look = CoreBench.streamTime(clock.seconds)
        state.withLock { state in
            for record in state.open {
                continuation.yield(.appeared(record))
            }
            if state.capabilities.interval != nil {
                continuation.yield(.lookedAt(look))
            }
            continuation.yield(.resynchronized)
            state.streams.append(continuation)
        }
        return stream
    }

    /// What the next subscription's opening restates.
    func setOpen(_ records: [ObservedConnection]) {
        state.withLock { $0.open = records }
    }

    /// Sends events on the latest subscription.
    func send(_ events: ConnectionEvent...) {
        state.withLock { state in
            for event in events {
                state.streams.last?.yield(event)
            }
        }
    }

    /// Ends the latest subscription's stream.
    func endStream() {
        state.withLock { $0.streams.last?.finish() }
    }
}

/// The session seam and the process records, from made-up processes.
final class RigSessions: SessionSource, FlowProcessSource {
    private let processes = Mutex<[ProcessKey: MadeProcess]>([:])
    /// What takes a process's place as soon as its records have been read once.
    private let successors = Mutex<[ProcessKey: MadeProcess]>([:])
    /// The process no answer comes for while it is held, and who waits for one.
    private let held = Mutex<(process: ProcessKey?, waiting: [CheckedContinuation<Void, Never>])>((nil, []))
    private let clock: RigClock

    init(_ clock: RigClock) {
        self.clock = clock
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
        let (stream, continuation) = AsyncStream.makeStream(of: SessionEvent.self)
        continuation.yield(.resynchronized)
        return stream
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

/// The store as the pipeline calls it: the plain model, and gates the test opens by hand.
actor RigSink: FlowSink {
    private(set) var model = SinkModel()
    private(set) var compactions = 0
    /// How many calls are inside it now, and the most there ever were.
    private(set) var inside = 0
    private(set) var mostInside = 0
    /// Whether it was told that Sight is about to quit.
    private(set) var isToldOfQuit = false
    private var isHeld = false
    private var isHeldUntilQuit = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// While held, a call does not come back, or not before a quit is announced.
    func hold(untilQuit: Bool = false) {
        isHeld = true
        isHeldUntilQuit = untilQuit
    }

    func release() {
        isHeld = false
        let waiting = waiting
        self.waiting = []
        waiting.forEach { $0.resume() }
    }

    /// Answers the next steps with these; `nil` lets one through.
    func fail(_ failures: [FlowSinkError?]) {
        model.failures = failures
    }

    func erase() {
        model.erase()
    }

    private func take(_ step: FlowStep) async throws(FlowSinkError) -> FlowStepResult {
        try await answer { $0.take(step) }
    }

    @discardableResult
    private func answer(_ work: (inout SinkModel) -> FlowStepResult) async throws(FlowSinkError) -> FlowStepResult {
        inside += 1
        mostInside = max(mostInside, inside)
        defer { inside -= 1 }
        if isHeld {
            await withCheckedContinuation { waiting.append($0) }
        }
        // As the database does: a write whose task is cancelled stores nothing.
        guard !Task.isCancelled else { throw .writeFailed }
        let result = work(&model)
        if case let .failed(error) = result {
            throw error
        }
        return result
    }

    func leftOpen() async throws(FlowSinkError) -> FlowLeftovers {
        guard case let .leftovers(found) = try await take(.readLeftovers) else { return .none }
        return found
    }

    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID {
        guard case let .opened(id) = try await take(.openRun(run.source, run)) else { throw .writeFailed }
        return id
    }

    func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        _ = try await take(.write(batch))
    }

    func scrubFarEnds(of browsers: Set<ActorKey>) async throws(FlowSinkError) -> FlowScrubResult {
        try await answer { $0.scrub(browsers) }
        return FlowScrubResult(connections: 0, compaction: .notOwed)
    }

    var compaction: FlowCompaction {
        .notOwed
    }

    /// What a write under way waits for ends, as a store gives up what may wait for another day.
    func prepareToQuit() {
        isToldOfQuit = true
        if isHeldUntilQuit {
            release()
        }
    }

    func compactIfOwed() async -> FlowCompaction {
        compactions += 1
        return .notOwed
    }
}

/// A pipeline with everything around it made up.
struct PipelineRig {
    let clock = RigClock()
    let provider: RigProvider
    let sessions: RigSessions
    let sink = RigSink()
    let pipeline: FlowPipeline

    init(limits: FlowLimits = FlowLimits(), _ processes: MadeProcess...) {
        provider = RigProvider(.sampling, clock)
        sessions = RigSessions(clock)
        for process in processes {
            sessions.add(process)
        }
        let clock = clock
        let streamTime = { @Sendable in CoreBench.streamTime(clock.seconds) }
        pipeline = FlowPipeline(
            sources: [FlowSource(id: .sampling, provider: provider, streamTime: streamTime) {
                FlowSourceStatus(state: .looking, processesOverLimit: .known(0))
            }],
            sessions: FlowSessionFeed(
                id: .sampling, sessions: sessions, processes: sessions, streamTime: streamTime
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

    /// Waits until something is so, for ten seconds at the most.
    func eventually(
        _ what: Comment,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () async -> Bool
    ) async throws {
        for _ in 0 ..< 10000 {
            if await isSo() {
                return
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        Issue.record(what, sourceLocation: sourceLocation)
        throw CancellationError()
    }

    /// Moves the clock on in steps of a tenth of a second until something is so, for some seconds of it at the most.
    func pass(
        _ seconds: Double,
        until what: Comment,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ isSo: () async -> Bool
    ) async throws {
        for _ in 0 ..< Int(seconds * 10) {
            if await isSo() {
                return
            }
            clock.advance(by: .milliseconds(100))
            try await Task.sleep(for: .milliseconds(1))
        }
        try await eventually(what, sourceLocation: sourceLocation, isSo)
    }

    /// The store's rows now.
    func rows() async -> [ConnectionID: SinkModel.Row] {
        await sink.model.rows
    }

    /// Whether the pipeline reads the provider's stream live.
    func isLive() async -> Bool {
        await pipeline.core.lanes[.sampling]?.phase == .live
    }
}
