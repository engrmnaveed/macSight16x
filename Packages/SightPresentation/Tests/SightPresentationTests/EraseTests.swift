// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// "Delete everything" as the app does it, through the live wiring (docs/engineering/architecture.md §6.4): what the
/// screens made by the wiring keep of the time before. Its button stands in the Settings window, so System's page is
/// usually out of sight then, and does not listen to the sampler. The sampler here reads a stand-in source on the
/// Mac's clock. Each test waits for what it needs to happen, never for a time.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct EraseTests {
    /// A CPU that is a quarter busy at every read: usage, user and system time.
    private struct SteadyCPU: MetricSource {
        let id = CPUFacts.source

        func capabilities() async -> SourceCapabilities {
            SystemTable.cpu
        }

        func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
            [
                MetricID(CPUMetric.usage): .known(0.25),
                MetricID(CPUMetric.user): .known(0.2),
                MetricID(CPUMetric.system): .known(0.05),
            ]
        }
    }

    /// A live wiring that has read the CPU at least once, over a store that knows every metric at 0.4 up to now, and
    /// the board its screens claim on.
    private struct World {
        let wiring: VitalsWiring
        let store: FixtureHistory
        let board: AttentionBoard
    }

    private static func world() async -> World {
        let store = FixtureHistory.known(0.4, through: .now)
        let began = Signal()
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [SteadyCPU()] },
            makeLiveProcesses: { VitalsWiringLiveTests.standInProcesses() },
            storeSession: { _, history in
                history.open(store)
                began.fire()
                await untilCancelled()
                history.close()
            }
        )
        let updates = await wiring.provider.updates()
        wiring.start()
        await began.wait()
        await sampled(updates)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        return World(wiring: wiring, store: store, board: board)
    }

    /// Returns once a sampler has read a source.
    private static func sampled(_ updates: AsyncStream<VitalsUpdate>) async {
        for await update in updates {
            if case .sampled = update {
                return
            }
        }
    }

    /// When each point on a feed's CPU charts was read, on the page it holds a model of.
    private static func times(_ feed: SystemFeed) -> [Date] {
        let lines = [feed.overview?.cpu?.usage, feed.cpuDetail?.usage, feed.cpuDetail?.user, feed.cpuDetail?.system]
        return lines.compactMap(\.self).flatMap { $0.now.series.points + $0.history.points }.map(\.time)
    }

    /// Whether a feed holds a model of either page.
    private static func hasModel(_ feed: SystemFeed) -> Bool {
        feed.overview != nil || feed.cpuDetail != nil
    }

    /// The CPU usage the sampler holds.
    private static func hour(_ wiring: VitalsWiring) async -> [MetricPoint] {
        await wiring.provider.points(of: MetricID(CPUMetric.usage), since: .distantPast)
    }

    // MARK: - The door

    /// What an erase of the store can answer, in its own words (`MetricsStore.eraseAll()`). Where old pages may remain
    /// in the files, the rows are gone all the same.
    enum StoreAnswer: CaseIterable {
        case erased, oldPagesMayRemain
    }

    @Test(arguments: StoreAnswer.allCases)
    func `the hour goes once the store has answered, whatever it says of its files`(answer: StoreAnswer) async {
        let wiring = await Self.world().wiring
        let asked = wiring.now()
        let given = await wiring.erase {
            let held = await Self.hour(wiring)
            #expect(held.contains { $0.time < asked }, "the store goes first")
            #expect(await wiring.provider.latestSample(of: CPUFacts.source) != nil)
            return answer
        }
        #expect(given == answer)
        #expect(await Self.hour(wiring).allSatisfy { $0.time >= asked })
        #expect(await wiring.stop(within: VitalsWiringLiveTests.untilEnded))
    }

    /// A store that throws has erased nothing (store.md §6), so nothing else goes either.
    @Test func `a store that throws leaves the hour, and what a page kept of it`() async {
        struct Refused: Error {}
        let world = await Self.world()
        let feed = world.wiring.makeSystemFeed(board: world.board, range: .hour)
        feed.setPage(.overview)
        await feed.settle()
        feed.setPage(nil)
        let before = await Self.hour(world.wiring)
        await #expect(throws: Refused.self) {
            try await world.wiring.erase { throw Refused() }
        }
        #expect(await Self.hour(world.wiring).prefix(before.count) == before[...])
        #expect(Self.hasModel(feed))
        feed.close()
        #expect(await world.wiring.stop(within: VitalsWiringLiveTests.untilEnded))
    }

    /// The app runs without history then, and the sampler holds an hour all the same.
    @Test func `on a Mac whose store did not open, the hour goes by the same door`() async {
        let wiring = VitalsWiring(
            demo: nil,
            makeLiveSources: { [SteadyCPU()] },
            makeLiveProcesses: { nil },
            storeSession: { _, _ in }
        )
        let updates = await wiring.provider.updates()
        wiring.start()
        await Self.sampled(updates)
        let asked = wiring.now()
        await wiring.erase {}
        #expect(await Self.hour(wiring).allSatisfy { $0.time >= asked })
        #expect(await wiring.stop(within: VitalsWiringLiveTests.untilEnded))
    }

    /// The per-process sampler runs only while the main window or Glance is open, so the list of programs it read last
    /// can be hours old.
    @Test func `the per-process sampler forgets its newest pass, once the store has erased`() async {
        struct Refused: Error {}
        let forgotten = CallCount()
        let processes = LiveProcesses(provider: ScriptedProcesses(), run: {}, forget: { forgotten.add() })
        let wiring = VitalsWiringLiveTests.liveWiring(factory: CallCount(), store: CallCount(), processes: processes)
        await #expect(throws: Refused.self) {
            try await wiring.erase { throw Refused() }
        }
        #expect(forgotten.value == 0)
        await wiring.erase { #expect(forgotten.value == 0, "the store goes first") }
        #expect(forgotten.value == 1)
    }

    // MARK: - System out of sight

    @Test(arguments: [SystemRoute.overview, .cpu], [SystemRange.hour, .day, .month])
    func `a page of System that cannot be seen at the erase has nothing to show again`(
        page: SystemRoute,
        range: SystemRange
    ) async {
        let world = await Self.world()
        let (wiring, store) = (world.wiring, world.store)
        let feed = wiring.makeSystemFeed(board: world.board, range: range)
        feed.setPage(page)
        await feed.settle()
        #expect(!Self.times(feed).isEmpty)
        feed.setPage(nil)
        #expect(!Self.times(feed).isEmpty, "kept to show again")

        let asked = wiring.now()
        await wiring.erase { await store.erase() }
        #expect(!Self.hasModel(feed))

        // Shown again, its first models have nothing from before, without the store's answer and with it.
        await store.hold()
        feed.setPage(page)
        await feed.settle(awaitingHistory: false)
        #expect(Self.times(feed).allSatisfy { $0 >= asked })
        await store.release()
        await feed.settle()
        #expect(Self.hasModel(feed))
        #expect(Self.times(feed).allSatisfy { $0 >= asked })
        feed.close()
        #expect(await wiring.stop(within: VitalsWiringLiveTests.untilEnded))
    }

    // MARK: - System in sight

    /// The person presses the button with the main window beside Settings, and puts that window away at once. What the
    /// page showed was to stay until its next model, and none comes to a page out of sight.
    @Test(arguments: [SystemRoute.overview, .cpu], [SystemRange.hour, .day, .month])
    func `a page of System in sight at the erase and hidden right after it shows nothing from before again`(
        page: SystemRoute,
        range: SystemRange
    ) async {
        let world = await Self.world()
        let (wiring, store) = (world.wiring, world.store)
        let feed = wiring.makeSystemFeed(board: world.board, range: range)
        feed.setPage(page)
        await feed.settle()
        #expect(!Self.times(feed).isEmpty)

        let asked = wiring.now()
        await store.hold()
        await wiring.erase { await store.erase() }
        feed.setPage(nil)
        #expect(Self.times(feed).allSatisfy { $0 >= asked })
        await store.release()
        await feed.settle()
        #expect(Self.times(feed).allSatisfy { $0 >= asked })

        feed.setPage(page)
        #expect(Self.times(feed).allSatisfy { $0 >= asked }, "what it draws at once")
        await feed.settle()
        #expect(Self.hasModel(feed))
        #expect(Self.times(feed).allSatisfy { $0 >= asked })
        feed.close()
        #expect(await wiring.stop(within: VitalsWiringLiveTests.untilEnded))
    }

    // MARK: - The meter

    /// A meter that fell far behind the sampler loses its messages, the erase among them. This one takes none, since it
    /// is never started. 10 MB/s half an hour ago leave 90 KB/s two cells; with no hour behind it, it fills the row.
    @Test func `the meter's peak goes with the hour, though the sampler's message never came to it`() async {
        let wiring = VitalsWiringLiveTests.liveWiring(factory: CallCount(), store: CallCount())
        let board = AttentionBoard(provider: wiring.provider, processes: nil, now: wiring.now)
        let display = CountingDisplay()
        let presenter = MeterPresenter(display: display, isDemo: false, increasedContrast: false)
        let meter = wiring.makeMeterFeed(board: board, presenter: presenter)
        let earlier = Meter.metric(.bytesPerSecond, 10_000_000, at: Meter.at(-1800)).series
        presenter.recordNetworkHour(received: earlier, sent: earlier, now: Meter.start)
        presenter.present(Meter.readings(at: Meter.start, received: 90000, sent: 0))
        #expect(presenter.picture?.rows[2] == 2)

        await wiring.erase {}
        presenter.present(Meter.readings(at: Meter.at(1), received: 90000, sent: 0))
        #expect(presenter.picture?.rows[2] == 4)
        meter.stop()
    }

    // MARK: - The wiring

    @Test func `the wiring keeps no feed of a window that has closed`() {
        let wiring = VitalsWiringLiveTests.liveWiring(factory: CallCount(), store: CallCount(), processes: nil)
        let board = AttentionBoard(provider: wiring.provider, processes: nil, now: wiring.now)
        weak var kept: SystemFeed?
        do {
            let feed = wiring.makeSystemFeed(board: board, range: .hour)
            kept = feed
            feed.close()
        }
        #expect(kept == nil)
    }
}
