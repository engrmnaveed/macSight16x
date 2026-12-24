// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Testing

/// Something one task waits for and another says has happened, as many times as it happens.
final class Signal: Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() {
        (stream, continuation) = AsyncStream.makeStream()
    }

    /// Says it has happened once more.
    func fire() {
        continuation.yield()
    }

    /// Returns once it has happened, one time for each time it was said to.
    func wait() async {
        for await _ in stream {
            return
        }
    }
}

/// Waits until the calling task is cancelled, without waking until then.
func untilCancelled() async {
    let (stream, continuation) = AsyncStream<Void>.makeStream()
    await withTaskCancellationHandler {
        for await _ in stream {}
    } onCancel: {
        continuation.finish()
    }
}

/// The live wiring (docs/engineering/views.md §11.6): the sampler and the history store run while the app does, the
/// per-process sampler only while the main window's System feed or Glance is open (its two owners: the tests in
/// `VitalsWiringLiveTests+Owners`), history is published as the store opens and closes, and quitting waits for them
/// for a bounded time. Nothing here reads this Mac: the sources and the per-process sampler are stood in for. Each test
/// waits for what it needs to happen, never for a time, and a limit ends one that waits for something that never
/// comes.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct VitalsWiringLiveTests {
    /// What `stop` may wait here, longer than a test may run: it answers once all has ended, and where something does
    /// not end, the test's time limit ends the wait. How busy the machine is decides nothing.
    static let untilEnded = Duration.seconds(3600)

    // MARK: - Live

    /// A stand-in for the live per-process sampler: a scripted provider, and a loop that counts its runs, says when
    /// one begins and ends, and waits to be cancelled.
    static func standInProcesses(
        _ processes: ScriptedProcesses = ScriptedProcesses(),
        runs: CallCount = CallCount(),
        began: Signal = Signal(),
        ended: Signal = Signal()
    ) -> LiveProcesses {
        LiveProcesses(provider: processes, run: {
            runs.add()
            began.fire()
            await untilCancelled()
            ended.fire()
        }, forget: {})
    }

    /// A live wiring over stand-in sources and a stand-in per-process sampler, whose store session reports the
    /// provider it was given and whether it ran off the main thread, publishes `opened` if given, says it has begun,
    /// then waits to be cancelled.
    static func liveWiring(
        factory: CallCount,
        store: CallCount,
        offMain: Written<Bool>? = nil,
        given: Written<any VitalsProvider>? = nil,
        processes: LiveProcesses? = VitalsWiringLiveTests.standInProcesses(),
        opened: (any VitalsHistoryProvider)? = nil,
        began: Signal = Signal()
    ) -> VitalsWiring {
        VitalsWiring(
            demo: nil,
            makeLiveSources: {
                factory.add()
                return [StandInSource(id: MeterSources.cpu)]
            },
            makeLiveProcesses: { processes },
            storeSession: { provider, history in
                offMain?.set(pthread_main_np() == 0)
                given?.set(provider)
                store.add()
                if let opened {
                    history.open(opened)
                }
                began.fire()
                await untilCancelled()
                history.close()
            }
        )
    }

    /// Returns once a provider has answered for a source: at once if it has, otherwise at the update that says so.
    static func answered(_ provider: any VitalsProvider, _ source: MetricSourceID) async {
        let updates = await provider.updates()
        guard await provider.capabilities(of: source) == nil else { return }
        for await update in updates {
            if case let .capabilitiesChanged(id, _) = update, id == source {
                return
            }
        }
    }

    @Test func `live, the sources are made once and the store is opened once it starts, off the main thread`() async {
        let factory = CallCount()
        let store = CallCount()
        let offMain = Written<Bool>()
        let given = Written<any VitalsProvider>()
        let began = Signal()
        let wiring = Self.liveWiring(factory: factory, store: store, offMain: offMain, given: given, began: began)
        #expect(factory.value == 1)
        #expect(store.value == 0)
        #expect(!wiring.isDemo)
        // The sampler's readings, and not the sampler: a cast does not reach its erase, here or in the store's feed.
        #expect(!(wiring.provider is VitalsSampler<ContinuousClock>))
        wiring.start()
        wiring.start()
        await began.wait()
        #expect(offMain.value == true)
        #expect(!(given.value is VitalsSampler<ContinuousClock>))
        let sampler = (wiring.provider as? ReadingsOnly)?.source as? VitalsSampler<ContinuousClock>
        let fed = (given.value as? ReadingsOnly)?.source as? VitalsSampler<ContinuousClock>
        #expect(sampler != nil && sampler === fed)
        #expect(await wiring.stop(within: Self.untilEnded))
        #expect(factory.value == 1)
        #expect(store.value == 1)
    }

    @Test func `live, the sampler runs once started and stops with the wiring`() async {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        wiring.start()
        await Self.answered(wiring.provider, MeterSources.cpu)
        #expect(await wiring.stop(within: Self.untilEnded))
    }

    /// With the main window closed nothing reads processes: starting the wiring does not run the per-process sampler.
    @Test func `live, the per-process sampler does not run while the window is closed`() async {
        let runs = CallCount()
        let processes = ScriptedProcesses()
        let wiring = Self.liveWiring(
            factory: CallCount(),
            store: CallCount(),
            processes: Self.standInProcesses(processes, runs: runs)
        )
        #expect(wiring.processes as? ScriptedProcesses === processes)
        wiring.start()
        await Self.answered(wiring.provider, MeterSources.cpu)
        // Stopping waits for every task the wiring started to end, so a run started would have been counted.
        #expect(await wiring.stop(within: Self.untilEnded))
        #expect(runs.value == 0)
    }

    /// The per-process sampler runs from the window's feed being made until it closes, and again with the next
    /// window's; quitting while it runs stops it too.
    @Test func `live, the per-process sampler runs while the window's feed is open`() async {
        let runs = CallCount()
        let began = Signal()
        let ended = Signal()
        let wiring = Self.liveWiring(
            factory: CallCount(),
            store: CallCount(),
            processes: Self.standInProcesses(runs: runs, began: began, ended: ended)
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        wiring.start()
        let feed = wiring.makeSystemFeed(board: board, range: .hour)
        await began.wait()
        #expect(runs.value == 1)
        feed.close()
        await ended.wait()
        let next = wiring.makeSystemFeed(board: board, range: .day)
        _ = wiring.makeSystemFeed(board: board, range: .day)
        await began.wait()
        #expect(await wiring.stop(within: Self.untilEnded))
        await ended.wait()
        #expect(runs.value == 2)
        next.close()
    }

    /// Quitting is final: a window's feed made once the wiring has stopped, as one opening while the app quits, does
    /// not start the per-process sampler again.
    @Test func `once stopped, a window's feed does not start the per-process sampler again`() async {
        let runs = CallCount()
        let began = Signal()
        let wiring = Self.liveWiring(
            factory: CallCount(),
            store: CallCount(),
            processes: Self.standInProcesses(runs: runs, began: began)
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        wiring.start()
        let open = wiring.makeSystemFeed(board: board, range: .hour)
        await began.wait()
        #expect(await wiring.stop(within: Self.untilEnded))
        let late = wiring.makeSystemFeed(board: board, range: .hour)
        // Stopping waits for every task the wiring started to end, so a run started after the first stop would have
        // been counted by the time the second returns.
        #expect(await wiring.stop(within: Self.untilEnded))
        #expect(runs.value == 1)
        open.close()
        late.close()
    }

    /// Live, "now" is the Mac's clock, the one the sampler dates its samples by as it reads them
    /// (`ContinuousClock.date(at:)`): a "now" taken before the sampler starts is no later than its first sample, and
    /// one taken after that sample has come is no earlier. The two are only ordered, never compared with a bound, so a
    /// busy machine cannot break it.
    @Test func `live, now is ordered with the sampler's own sample dates`() async throws {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        let updates = await wiring.provider.updates()
        let before = wiring.now()
        wiring.start()
        var sampled: Date?
        for await update in updates {
            if case let .sampled(sample) = update {
                sampled = sample.time
                break
            }
        }
        let after = wiring.now()
        let time = try #require(sampled)
        #expect(before <= time)
        #expect(time <= after)
        #expect(await wiring.stop(within: Self.untilEnded))
    }

    @Test func `live, the list of sources is the sources made, before any has answered`() async {
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount())
        #expect(await wiring.sources() == [MeterSources.cpu])
        #expect(await wiring.provider.capabilities().isEmpty)
    }

    /// History is opening until the store session puts the store in it, and closed once the session has ended.
    @Test func `live, history opens with the store and closes with it`() async {
        let store = FixtureHistory()
        let began = Signal()
        let wiring = Self.liveWiring(factory: CallCount(), store: CallCount(), opened: store, began: began)
        guard case .opening = wiring.history.current.state else {
            Issue.record("History is opening before the store session runs")
            return
        }
        wiring.start()
        await began.wait()
        guard case let .open(opened) = wiring.history.current.state else {
            Issue.record("History is open once the store session has opened the store")
            return
        }
        #expect(opened as? FixtureHistory === store)
        #expect(await wiring.stop(within: Self.untilEnded))
        guard case .closed = wiring.history.current.state else {
            Issue.record("History is closed once the store session has ended")
            return
        }
    }

    /// A store session that returns without opening the store, as one that could not open it does: the sampler runs,
    /// and history is closed, so a chart says it could not be opened rather than waiting.
    @Test func `live, a store that does not open closes history and leaves the sampler running`() async {
        let ended = Signal()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [StandInSource(id: MeterSources.cpu)] },
            makeLiveProcesses: { nil },
            storeSession: { _, _ in ended.fire() }
        )
        wiring.start()
        await ended.wait()
        await Self.answered(wiring.provider, MeterSources.cpu)
        #expect(await wiring.stop(within: Self.untilEnded))
        guard case .closed = wiring.history.current.state else {
            Issue.record("History is closed once a store session that did not open it has returned")
            return
        }
    }

    /// Quitting cannot be held up by a store that does not return. The store here returns only when the test lets it,
    /// after `stop` has answered, so the answer proves that `stop` gave up; no reading of the clock is compared with
    /// a bound, which a busy machine would break.
    @Test func `stopping gives up waiting after its limit`() async {
        let (held, release) = AsyncStream<Void>.makeStream()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            makeLiveProcesses: { Self.standInProcesses() },
            storeSession: { _, _ in
                // Does not answer cancellation, as a write that does not return would: the wait it awaits is a task
                // of its own, which the store's cancellation does not reach.
                await Task.detached { for await _ in held {} }.value
            }
        )
        wiring.start()
        #expect(await wiring.stop(within: .milliseconds(200)) == false)
        release.finish()
    }

    /// Nor by a per-process pass that does not return, with the main window open.
    @Test func `stopping gives up on a per-process sampler that does not end`() async {
        let (held, release) = AsyncStream<Void>.makeStream()
        let began = Signal()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [] },
            makeLiveProcesses: {
                LiveProcesses(provider: ScriptedProcesses(), run: {
                    began.fire()
                    await Task.detached { for await _ in held {} }.value
                }, forget: {})
            },
            storeSession: { _, _ in }
        )
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        wiring.start()
        let feed = wiring.makeSystemFeed(board: board, range: .hour)
        await began.wait()
        #expect(await wiring.stop(within: .milliseconds(200)) == false)
        release.finish()
        feed.close()
    }

    // MARK: - History handle

    @Test func `the history handle counts each change, and closing twice is one change`() {
        let handle = VitalsHistoryHandle()
        #expect(handle.current.generation == 0)
        handle.open(FixtureHistory())
        #expect(handle.current.generation == 1)
        handle.close()
        handle.close()
        #expect(handle.current.generation == 2)
        guard case .closed = handle.current.state else {
            Issue.record("The handle is closed")
            return
        }
    }
}
