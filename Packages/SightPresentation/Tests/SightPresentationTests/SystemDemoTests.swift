// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's overview in demo mode through the app's own wiring (docs/engineering/views.md §11.7): the copy guide's
/// sample vitals at 10:02 in every range, from the sample hour, demo mode's thirty days of history with their one
/// absence, and its per-process figures at 10:02 (architecture §15.1); demo mode reads nothing of this Mac.
@Suite(.hangCeiling)
@MainActor
struct SystemDemoTests {
    struct Shown {
        let feed: SystemFeed
        let wiring: VitalsWiring
        let factory: CallCount
        let store: CallCount
    }

    /// Demo mode's feed, as the app wires it, with the overview shown at a range.
    static func shown(_ range: SystemRange) async -> Shown {
        let shown = await wired(range)
        shown.feed.setPage(.overview)
        await shown.feed.settle()
        return shown
    }

    /// Demo mode's feed at a range on a sample Mac, as the app wires it, with no page shown yet.
    static func wired(_ range: SystemRange, on mac: DemoMac = .laptop) async -> Shown {
        let factory = CallCount()
        let store = CallCount()
        // As the app wires demo mode: the session's vitals, history and per-process figures, on its clock.
        let session = VitalsWiringTests.session(on: mac)
        let wiring = VitalsWiringTests.demoWiring(
            session,
            factory: factory,
            store: store,
            history: session.history,
            processes: session.processUsage
        )
        wiring.start()
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let feed = wiring.makeSystemFeed(board: board, range: range)
        // Demo mode works its thirty days out as they are asked for, which in a debug build on a busy Mac takes longer
        // than an answer is awaited (§11.4). These tests are about what is drawn, so the deadline never passes.
        let deadline = FixtureDeadline()
        feed.charts.reader.wait = { await deadline.wait($0) }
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
        await shown.wiring.stop(within: .seconds(5))
        #expect(shown.factory.value == 0)
        #expect(shown.store.value == 0)
    }

    /// An app's name as the lists give it, or "?" when it is not known.
    static func name(_ name: Observed<ObservedString>) -> String {
        guard case let .known(name) = name else { return "?" }
        return name.untrusted
    }

    static func names(_ list: Observed<SystemUserList>?) -> [String] {
        guard case let .known(list)? = list else { return [] }
        return list.rows.map { Self.name($0.name) }
    }

    /// The lists are the sample day's at 10:02, as the frames draw them (architecture §15.1, M1-23): the table's five
    /// apps and 33 more, and each panel's three.
    @Test(arguments: SystemRange.allCases)
    func `demo mode lists the sample day's apps that use the most`(range: SystemRange) async throws {
        let shown = await Self.shown(range)
        let overview = try #require(shown.feed.overview)
        guard case let .known(table)? = overview.topUsers else {
            Issue.record("The table is known in demo mode")
            return
        }
        #expect(table.rows.map { Self.name($0.name) } == ["Claude Code", "Xcode", "Cursor", "macOS", "Slack"])
        #expect(table.moreApps == 33)
        #expect(table.scope == .yourProcesses)
        #expect(table.notReadable == 214)
        #expect(Self.names(overview.cpu?.users) == ["Claude Code", "Xcode", "Cursor"])
        #expect(Self.names(overview.memory?.users) == ["Xcode", "macOS", "Claude Code"])
        #expect(Self.names(overview.disk?.users) == ["Xcode", "Claude Code", "Safari"])
        #expect(Self.names(overview.battery?.users) == ["Claude Code", "Xcode", "Cursor"])
        await shown.wiring.stop(within: .seconds(5))
    }

    /// The sample hour covers the whole of the last hour, so the hour's charts say nothing. A longer chart draws demo
    /// mode's history over its whole range, with nothing missing and no record that begins late, and one break: the
    /// night of the sample day when Sight was not running, 03:25 to 07:41, which a day draws as 256 minutes and a week
    /// and thirty days as the 16 quarter hours it covers whole.
    @Test(arguments: SystemRange.allCases)
    func `demo mode draws the sample hour and thirty days of history, with one gap`(range: SystemRange) async throws {
        let shown = await Self.shown(range)
        let overview = try #require(shown.feed.overview)
        let window = ChartRange(range).window(endingAt: VitalsWiringTests.now)
        let lines = try [
            #require(overview.cpu?.usage), #require(overview.memory?.usage), #require(overview.network?.received),
            #require(overview.network?.sent), #require(overview.disk?.read), #require(overview.disk?.write),
            #require(overview.battery?.charge),
        ]
        let gap: TimeInterval = switch range {
        case .hour: 0
        case .day: 256 * 60
        case .week, .month: 16 * 15 * 60
        }
        for line in lines {
            #expect(line.note.missingHistory == nil)
            #expect(line.note.recordedSince == nil)
            #expect(line.history.points.first.map { $0.time < window.start.addingTimeInterval(3600) } == true)
            if range == .hour {
                #expect(line.note == ChartNote.none)
            } else {
                #expect(line.note.breaks.map(\.duration) == [gap])
                #expect(line.note.breaks.first.map { window.contains($0.start) && window.contains($0.end) } == true)
            }
        }
        #expect(!overview.isCollecting)
        await shown.wiring.stop(within: .seconds(5))
    }
}
