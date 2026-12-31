// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Synchronization

/// The whole pipeline, as the app runs it, over the real store: its tasks, a provider and a session seam the test
/// speaks for, and a clock it moves by hand.
struct PipelineStage {
    /// A provider that is told of every connection. Its reader is given an empty opening, and then what the test sends.
    private final class Provider: ConnectionProvider {
        private let stream = Mutex<ReadStream<ConnectionEvent>?>(nil)

        /// Whether every event sent was taken.
        var isRead: Bool {
            stream.withLock { $0?.isRead ?? false }
        }

        func capabilities() async -> ProviderCapabilities {
            .contentFilter(watchOnly: true)
        }

        func setConnectionAttention(_: Attention) async {}

        func events() -> AsyncStream<ConnectionEvent> {
            let stream = ReadStream<ConnectionEvent>()
            stream.send(.resynchronized)
            self.stream.withLock { $0 = stream }
            return stream.reading()
        }

        func send(_ event: ConnectionEvent) {
            stream.withLock { $0?.send(event) }
        }
    }

    /// A seam that knows some programs and no session, or what a real engine says.
    private final class Sessions: SessionSource, FlowProcessSource {
        let programs = Mutex<[ProcessKey: PipelineProgram]>([:])
        let engine = Mutex<SessionSeam<ToldRecognizer>?>(nil)
        private let feed = Mutex<ReadStream<SessionEvent>?>(nil)

        /// Whether every event of the feed was taken.
        var isRead: Bool {
            feed.withLock { $0?.isRead ?? false }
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

        func missed(_ gap: ObservationGap) {
            feed.withLock {
                $0?.send(.gap(gap))
                $0?.send(.resynchronized)
            }
        }

        func attribution(of process: ProcessKey) async -> SessionAttribution {
            answer(for: process).answer.map { .answered($0) } ?? .notYetSeen
        }

        func records(along process: ProcessKey) async -> [ObservedProcess] {
            answer(for: process).records
        }

        private func answer(for process: ProcessKey) -> FlowAnswer {
            if let seam = engine.withLock(\.self) {
                return FlowAnswer(of: process, from: seam)
            }
            return programs.withLock { $0[process] }?.answer(at: 0) ?? .notYet
        }
    }

    let pipeline: FlowPipeline
    private let provider = Provider()
    private let sessions = Sessions()
    let clock = HandClock()
    /// The database the store writes to.
    let flows: FlowsDatabase
    /// The store as the pipeline has it.
    let watched: WatchedStore
    /// The store, when it is one whose writes the test can hold.
    private let held: HeldStore?

    init(
        over store: any FlowSink,
        in flows: FlowsDatabase,
        browsers: BrowserList = PipelineProgram.browsers,
        limits: FlowLimits = FlowLimits(),
        start: Duration = .zero,
        sessionSource: ConnectionProviderID = .sampling
    ) {
        self.flows = flows
        watched = WatchedStore(store)
        held = store as? HeldStore
        let clock = clock
        clock.advance(by: start)
        let seconds = { @Sendable in clock.now.offset / .seconds(1) }
        let streamTime = { @Sendable in StoreBench.streamTime(seconds()) }
        let flowClock = FlowClock(
            appStarted: Made.time(seconds()),
            elapsed: { clock.now.offset },
            storeTime: { Made.time(seconds()) },
            sleep: { try await clock.sleep(until: HandClock.Instant(offset: $0), tolerance: nil) }
        )
        pipeline = FlowPipeline(
            sources: [FlowSource(id: .contentFilter, provider: provider, streamTime: streamTime) {
                FlowSourceStatus(state: .looking, processesOverLimit: .known(0), watchLimited: nil, lookLimited: nil)
            }],
            sessions: FlowSessionFeed(
                id: sessionSource, sessions: sessions, processes: sessions, streamTime: streamTime
            ),
            sink: watched,
            clock: flowClock,
            core: FlowCore(
                sources: [.contentFilter],
                sessions: sessionSource,
                personUserID: 501,
                browsers: browsers,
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

    /// The answers are those of a real session engine from now on.
    func set(_ engine: SessionSeam<ToldRecognizer>) {
        sessions.engine.withLock { $0 = engine }
    }

    func send(_ event: ConnectionEvent) {
        provider.send(event)
    }

    func missedSessions(_ gap: ObservationGap) {
        sessions.missed(gap)
    }

    /// Whether the pipeline has done all it can until the clock moves or the test does something: every event is taken
    /// that there is room for, nothing is due, and no question and no step of the store is under way, but for a write
    /// the test holds. Asking the provider for its counts is not looked at.
    func isAtRest() async -> Bool {
        // The pipeline's timer sleeps, and nothing else does.
        guard clock.waiting.count == 1 else { return false }
        let isProviderRead = provider.isRead
        let isFeedRead = sessions.isRead
        let isWriteHeld = await held?.isWriting ?? false
        // Read last, and at once: what the pipeline still does shows here until it is done.
        let core = await pipeline.core
        return (isProviderRead || !core.canRead(.contentFilter))
            && (isFeedRead || !core.canReadSessions)
            && core.asks.asking == nil
            && (!core.isStepUnderWay || isWriteHeld)
            && !core.hasStep
            && core.nextDue > clock.now.offset
    }
}

extension FlowStore {
    /// The connections stored, or `nil` while none may be read. The pipeline names the browsers at its start and after
    /// an erase, and none is given until the store has cleared by them.
    func recordsOnceCleared() async throws(FlowReadError) -> [FlowRecord]? {
        do {
            return try await changes(after: 0, limit: 100).records
        } catch {
            guard case .clearing = error else { throw error }
            return nil
        }
    }
}
