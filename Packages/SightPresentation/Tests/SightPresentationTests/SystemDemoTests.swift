// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's overview in demo mode through the app's own wiring (docs/engineering/views.md §10): the copy guide's
/// sample vitals at 10:02 in every range, from the sample hour alone. Demo mode has no history older than the hour and
/// no per-process figures yet (M1-19's second part, M1-23), so every longer chart says it shows only the last hour and
/// the lists are left out; demo mode reads nothing of this Mac.
@MainActor
struct SystemDemoTests {
    struct Shown {
        let feed: SystemFeed
        let wiring: VitalsWiring
        let factory: CallCount
        let store: CallCount
    }

    static func shown(_ range: SystemRange) async -> Shown {
        let factory = CallCount()
        let store = CallCount()
        let wiring = VitalsWiringTests.demoWiring(VitalsWiringTests.session(), factory: factory, store: store)
        wiring.start()
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let feed = SystemFeed(
            provider: wiring.provider,
            now: wiring.now,
            sources: { await wiring.sources() },
            history: wiring.history,
            processes: wiring.processes,
            board: board,
            range: range
        )
        feed.setPage(.overview)
        await feed.settle()
        return Shown(feed: feed, wiring: wiring, factory: factory, store: store)
    }

    /// Whether a metric's value now is the guide's figure as the panel writes it: within half its last digit.
    static func reads(_ metric: VitalMetric?, _ figure: Double, at now: Date, digits: Int = 3) -> Bool {
        guard case let .value(value)? = metric?.state(at: now) else { return false }
        return reads(value, figure, digits: digits)
    }

    static func reads(_ value: Double, _ figure: Double, digits: Int = 3) -> Bool {
        let unit = pow(10, log10(abs(figure)).rounded(.down) + 1 - Double(digits))
        return abs(value - figure) <= unit / 2
    }

    @Test(arguments: SystemRange.allCases)
    func `demo mode at 10:02 shows the copy guide's vitals in every range`(range: SystemRange) async throws {
        let shown = await Self.shown(range)
        let overview = try #require(shown.feed.overview)
        let now = VitalsWiringTests.now
        #expect(overview.now == now)
        #expect(overview.range == ChartRange(range))
        #expect(overview.panels == [.cpu, .memory, .network, .disk, .battery])
        #expect(Self.reads(overview.cpu?.usage.now, 0.23, at: now, digits: 2))
        #expect(Self.reads(overview.cpu?.load, 2.41, at: now))
        #expect(Self.reads(overview.memory?.usage.now, 0.61, at: now, digits: 2))
        #expect(overview.memory?.installed == .known(24 * 1_073_741_824))
        #expect(overview.memory?.pressure == .normal)
        #expect(Self.reads(overview.network?.received.now, 4_200_000, at: now, digits: 2))
        #expect(Self.reads(overview.network?.sent.now, 310_000, at: now))
        #expect(Self.reads(overview.disk?.free, 412_000_000_000, at: now))
        guard case let .known(total)? = overview.disk?.total else {
            Issue.record("The startup volume's size is known")
            return
        }
        #expect(Self.reads(Double(total), 994_000_000_000))
        #expect(Self.reads(overview.disk?.read.now, 18_000_000, at: now, digits: 2))
        #expect(Self.reads(overview.disk?.write.now, 6_000_000, at: now, digits: 2))
        #expect(Self.reads(overview.battery?.charge.now, 0.78, at: now, digits: 2))
        #expect(overview.battery?.timeLine == .timeLeft(.known(5 * 3600 + 12 * 60)))
        #expect(overview.notices.isEmpty)
        #expect(!overview.isCollecting)
        // No per-process figures in demo mode yet (M1-23): the lists are left out.
        #expect(overview.topUsers == nil)
        #expect(overview.cpu?.users == nil)
        await shown.wiring.stop(within: .seconds(5))
        #expect(shown.factory.value == 0)
        #expect(shown.store.value == 0)
    }

    /// The sample hour covers the whole of the last hour, so the hour's charts say nothing. A longer chart has no
    /// history to read in demo mode yet, so it draws the hour at its right-hand end and says that only the last hour
    /// is shown; nothing in it is older than the hour.
    @Test(arguments: SystemRange.allCases)
    func `demo mode draws the sample hour, and says a longer chart has only the hour`(range: SystemRange) async throws {
        let shown = await Self.shown(range)
        let overview = try #require(shown.feed.overview)
        let hourAgo = VitalsWiringTests.now.addingTimeInterval(-3600)
        let lines = try [
            #require(overview.cpu?.usage), #require(overview.memory?.usage), #require(overview.network?.received),
            #require(overview.network?.sent), #require(overview.disk?.read), #require(overview.disk?.write),
            #require(overview.battery?.charge),
        ]
        for line in lines {
            #expect(line.history.points.first.map { $0.time >= hourAgo } == true)
            #expect(line.note.breaks.isEmpty)
            if range == .hour {
                #expect(line.note == ChartNote.none)
            } else {
                #expect(line.note.missingHistory == MissingHistory(reason: .notOpen, shown: .lastHour))
            }
        }
        await shown.wiring.stop(within: .seconds(5))
    }
}
