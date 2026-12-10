// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The CPU detail's table of top users, in its two kinds: B17's, with a bar that is a share of the CPU in use and no
/// memory column, and the overview's, which is what it was (B17, B16; views.md §2). Nothing here draws.
struct CPUDetailTableTests {
    private let formatter = FixedRendering.formatter
    private let now = CPUDetailSamples.now

    private func model(_ detail: CPUDetail = CPUDetailSamples.detail()) -> CPUDetailModel {
        CPUDetailModel(detail, formatter: formatter)
    }

    private func table(_ detail: CPUDetail = CPUDetailSamples.detail()) throws -> SystemTableModel {
        try #require(model(detail).table)
    }

    private func rows(_ table: SystemTableModel) throws -> [SystemTableModel.Row] {
        guard case let .rows(rows) = table.body else {
            Issue.record("the table has no rows")
            return []
        }
        return rows
    }

    /// No per-process provider at all: no table. Before its first pass: skeleton rows. Where it cannot be read: a word.
    @Test func `the table follows the per-process provider`() throws {
        let calm = CPUDetailSamples.detail()
        let withoutProvider = CPUDetail(
            now: now, range: .lastHour, usage: calm.usage, user: calm.user, system: calm.system, cores: calm.cores,
            loadAverages: calm.loadAverages, coreCount: calm.coreCount, bootTime: calm.bootTime, topUsers: nil
        )
        #expect(model(withoutProvider).table == nil)
        guard case .notRead = try table(CPUDetailSamples.collecting).body else {
            Issue.record("the collecting detail has rows")
            return
        }
        guard case .unavailable = try table(CPUDetailSamples.unavailable).body else {
            Issue.record("the unavailable detail has rows")
            return
        }
    }

    /// B17's table has no memory column and a bar beside CPU: a share of the CPU in use now (23%).
    @Test func `the CPU detail's table has a bar that is a share of the CPU in use, and no memory`() throws {
        let table = try table()
        #expect(table.kind == .cpuDetail(inUse: 0.23))
        #expect(table.kind.showsBar)
        #expect(!table.kind.showsMemory)
        let rows = try rows(table)
        #expect(rows.map(\.name) == ["Claude Code", "Xcode", "Cursor", "macOS", "Slack"])
        let shares = try rows.map { try #require($0.bar).filled }
        let expected = [0.09, 0.05, 0.04, 0.03, 0.01].map { $0 / 0.23 }
        for (share, wanted) in zip(shares, expected) {
            #expect(abs(share - wanted) < 1e-9)
        }
    }

    /// The overview's table is what it was: no bar, with memory.
    @Test func `the overview's table has no bar`() throws {
        let overview = SystemTableModel(.known(SystemSamples.table), formatter: formatter)
        #expect(overview.kind == .overview)
        #expect(try rows(overview).allSatisfy { $0.bar == nil })
        #expect(overview.kind.showsMemory)
        #expect(!overview.kind.showsBar)
    }

    /// The two reads are separate, so a row can be above the whole: its bar is full and no share above 100% is read.
    /// With no CPU in use now, or a figure that cannot be right, there is no bar.
    @Test func `a bar is full for a figure above the whole and absent where there is none`() throws {
        func row(_ cpu: Observed<Double>) -> SystemTableRow {
            SystemTableRow(
                id: SystemSamples.app("A"), name: SystemSamples.name("A"), processCount: 1, cpu: cpu,
                memory: .known(1), power: .known(1), members: [], moreMembers: 0
            )
        }
        func bars(inUse: Double?, _ cpu: Observed<Double>) throws -> RowBar? {
            let users = SystemTopUsers(rows: [row(cpu)], moreApps: 0, scope: .yourProcesses, notReadable: 0)
            let table = SystemTableModel(.known(users), formatter: formatter, kind: .cpuDetail(inUse: inUse))
            return try #require(rows(table).first).bar
        }
        #expect(try bars(inUse: 0.1, .known(0.25)) == RowBar(filled: 1, spokenShare: nil))
        #expect(try bars(inUse: 0.4, .known(0.1))?.spokenShare == 0.25)
        #expect(try bars(inUse: nil, .known(0.1)) == nil)
        #expect(try bars(inUse: 0, .known(0.1)) == RowBar(filled: 1, spokenShare: nil))
        #expect(try bars(inUse: 0, .known(0)) == nil)
        #expect(try bars(inUse: 0.4, .known(-1)) == nil)
        #expect(try bars(inUse: 0.4, .known(2)) == nil)
        #expect(try bars(inUse: 0.4, .unknown(.notReported)) == nil)
        #expect(try bars(inUse: 1.5, .known(0.1)) == nil)
    }
}
