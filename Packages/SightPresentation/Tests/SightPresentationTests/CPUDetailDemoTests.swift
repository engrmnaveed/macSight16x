// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The CPU detail in demo mode through the app's own wiring (docs/engineering/views.md §11.7): the copy guide's CPU at
/// 10:02 in every range (A7a's figures), from the sample hour, demo mode's thirty days of history with their one
/// absence, and its per-process figures at 10:02; demo mode reads nothing of this Mac.
@Suite(.hangCeiling)
@MainActor
struct CPUDetailDemoTests {
    /// Demo mode's feed, as the app wires it, with the CPU detail shown at a range.
    static func shown(_ range: SystemRange) async -> SystemDemoTests.Shown {
        let shown = await SystemDemoTests.wired(range)
        shown.feed.setPage(.cpu)
        await shown.feed.settle()
        return shown
    }

    @Test(arguments: SystemRange.allCases)
    func `demo mode at 10:02 shows the copy guide's CPU in every range`(range: SystemRange) async throws {
        let shown = await Self.shown(range)
        let detail = try #require(shown.feed.cpuDetail)
        let now = VitalsWiringTests.now
        #expect(detail.now == now)
        #expect(detail.range == ChartRange(range))
        #expect(SystemDemoTests.reads(detail.usage.now, 0.23, at: now, digits: 2))
        #expect(SystemDemoTests.reads(detail.user.now, 0.17, at: now, digits: 2))
        #expect(SystemDemoTests.reads(detail.system.now, 0.06, at: now, digits: 1))
        let loads = [2.41, 2.18, 1.96]
        #expect(detail.loadAverages.count == 3)
        for (load, figure) in zip(detail.loadAverages, loads) {
            #expect(SystemDemoTests.reads(load, figure, at: now))
        }
        #expect(detail.coreCount == .known(12))
        #expect(detail.bootTime == .known(now.addingTimeInterval(-(6 * 86400 + 4 * 3600))))
        // Twelve cores, each read now, whose mean is the whole processor's.
        let cores = detail.cores.compactMap { core -> Double? in
            guard case let .value(value) = core.state(at: now) else { return nil }
            return value
        }
        #expect(cores.count == 12)
        guard case let .value(usage) = detail.usage.now.state(at: now) else {
            Issue.record("Usage is read at 10:02")
            return
        }
        #expect(abs(cores.reduce(0, +) / 12 - usage) < 0.000_001)
        #expect(!detail.isCollecting)
        await shown.wiring.stop(within: .seconds(5))
        #expect(shown.factory.value == 0)
        #expect(shown.store.value == 0)
    }

    /// The table is the sample day's at 10:02, as the frames draw it: five apps and 33 more.
    @Test func `demo mode's CPU detail lists the sample day's apps that use the most CPU`() async throws {
        let shown = await Self.shown(.hour)
        let detail = try #require(shown.feed.cpuDetail)
        guard case let .known(table)? = detail.topUsers else {
            Issue.record("The table is known in demo mode")
            return
        }
        #expect(table.rows.map { SystemDemoTests.name($0.name) } == [
            "Claude Code",
            "Xcode",
            "Cursor",
            "macOS",
            "Slack",
        ])
        #expect(table.moreApps == 33)
        #expect(table.rows.firstIndex { $0.id == .macOS } == 3)
        #expect(table.rows.first { $0.id == .macOS }?.moreMembers == 208)
        await shown.wiring.stop(within: .seconds(5))
    }

    /// The sample hour covers the last hour, so the hour's chart says nothing. A longer chart draws demo mode's history
    /// for usage, user and system time over its whole range, with the one break of the sample night.
    @Test(arguments: SystemRange.allCases)
    func `demo mode's CPU detail draws the hour and thirty days of history, with one gap`(range: SystemRange)
        async throws
    {
        let shown = await Self.shown(range)
        let detail = try #require(shown.feed.cpuDetail)
        let window = ChartRange(range).window(endingAt: VitalsWiringTests.now)
        let gap: TimeInterval = switch range {
        case .hour: 0
        case .day: 256 * 60
        case .week, .month: 16 * 15 * 60
        }
        for line in CPUDetailFeedTests.lines(of: detail) {
            #expect(line.note.missingHistory == nil)
            #expect(line.note.recordedSince == nil)
            #expect(line.history.points.first.map { $0.time < window.start.addingTimeInterval(3600) } == true)
            if range == .hour {
                #expect(line.note == ChartNote.none)
            } else {
                #expect(line.note.breaks.map(\.duration) == [gap])
            }
        }
        await shown.wiring.stop(within: .seconds(5))
    }
}
