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
        for await update in updates {
            if case .sampled = update {
                break
            }
        }
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        return World(wiring: wiring, store: store, board: board)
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
        await store.erase()
        await wiring.eraseHour()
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

    // MARK: - The meter

    /// A meter that fell far behind the sampler loses its messages, the erase among them. This one takes none, since it
    /// is never started. 10 MB/s an hour's half ago leave 90 KB/s two cells; with no hour behind it, it fills the row.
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

        await wiring.eraseHour()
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
