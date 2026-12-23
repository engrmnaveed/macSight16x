// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Synchronization
import Testing

/// The whole pipeline, as the app runs it, over the real store: its tasks, a provider and a session seam the test
/// speaks for, and a clock it moves by hand.
struct PipelineStage {
    /// A provider that is told of every connection. Its reader is given an empty opening, and then what the test sends.
    private final class Provider: ConnectionProvider {
        private let reader = Mutex<AsyncStream<ConnectionEvent>.Continuation?>(nil)

        func capabilities() async -> ProviderCapabilities {
            .contentFilter(watchOnly: true)
        }

        func setConnectionAttention(_: Attention) async {}

        func events() -> AsyncStream<ConnectionEvent> {
            let (stream, continuation) = AsyncStream.makeStream(of: ConnectionEvent.self)
            continuation.yield(.resynchronized)
            reader.withLock { $0 = continuation }
            return stream
        }

        func send(_ event: ConnectionEvent) {
            _ = reader.withLock { $0?.yield(event) }
        }
    }

    /// A seam that knows some programs and no session.
    private final class Sessions: SessionSource, FlowProcessSource {
        let programs = Mutex<[ProcessKey: PipelineProgram]>([:])

        func events() -> AsyncStream<SessionEvent> {
            let (stream, continuation) = AsyncStream.makeStream(of: SessionEvent.self)
            continuation.yield(.resynchronized)
            return stream
        }

        func snapshot() async -> SessionSnapshot {
            .empty
        }

        func attribution(of process: ProcessKey) async -> SessionAttribution {
            answer(for: process).answer.map { .answered($0) } ?? .notYetSeen
        }

        func records(along process: ProcessKey) async -> [ObservedProcess] {
            answer(for: process).records
        }

        private func answer(for process: ProcessKey) -> FlowAnswer {
            programs.withLock { $0[process] }?.answer(at: 0) ?? .notYet
        }
    }

    let pipeline: FlowPipeline
    private let provider = Provider()
    private let sessions = Sessions()
    private let clock = HandClock()

    init(over store: any FlowSink, limits: FlowLimits = FlowLimits()) {
        let clock = clock
        let seconds = { @Sendable in clock.now.offset / .seconds(1) }
        let streamTime = { @Sendable in StoreBench.streamTime(seconds()) }
        let flowClock = FlowClock(
            elapsed: { clock.now.offset },
            storeTime: { Made.time(seconds()) },
            sleep: { try await clock.sleep(until: HandClock.Instant(offset: $0), tolerance: nil) }
        )
        pipeline = FlowPipeline(
            sources: [FlowSource(id: .contentFilter, provider: provider, streamTime: streamTime) {
                FlowSourceStatus(state: .looking, processesOverLimit: .known(0))
            }],
            sessions: FlowSessionFeed(
                id: .sampling, sessions: sessions, processes: sessions, streamTime: streamTime
            ),
            sink: store,
            clock: flowClock,
            core: FlowCore(
                sources: [.contentFilter],
                sessions: .sampling,
                personUserID: 501,
                browsers: PipelineProgram.browsers,
                agents: .none,
                limits: limits,
                at: flowClock.moment
            )
        )
    }

    /// The pipeline's clock, in seconds.
    var now: Double {
        clock.now.offset / .seconds(1)
    }

    /// The seam's answers for a program are those it gives at second 0 from now on.
    func set(_ program: PipelineProgram) {
        sessions.programs.withLock { $0[program.key] = program }
    }

    func send(_ event: ConnectionEvent) {
        provider.send(event)
    }

    /// Starts, and waits until the provider is read live.
    func start() async throws {
        await pipeline.start()
        try await reach("The provider is read") { await pipeline.core.lanes[.contentFilter]?.phase == .live }
    }

    /// Waits until something is so, moving the clock on in tenths of a second, for some seconds of it at the most.
    func pass(_ seconds: Double, until what: Comment, _ isSo: () async throws -> Bool) async throws {
        for _ in 0 ..< Int(seconds * 10) {
            if try await isSo() {
                return
            }
            clock.advance(by: .milliseconds(100))
            try await Task.sleep(for: .milliseconds(1))
        }
        try await reach(what, isSo)
    }

    /// Waits until something is so, with no time passing.
    func reach(_ what: Comment, _ isSo: () async throws -> Bool) async throws {
        try #require(await eventually(isSo), what)
    }
}
