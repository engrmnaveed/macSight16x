// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The CPU detail laid out against the numbers of the frame B17 (`docs/design/handoff`), in light and dark, at the
/// first window's content (972 × 708) and the smallest's (752 × 548).
///
/// From B17: the page's three parts are 12 apart (`gap: 12px`); the now block is 256 wide, its rows' labels in a 96
/// column 12 before their values, 4 apart; each core is a 20 × 44 well, 8 apart, with its number 4 under it; the cards
/// pad 12 above and below and 16 across; the chart is 96 tall, with a 30 column of labels 8 after it, and five time
/// labels under it; the table's rows are 28, its bar column 160. Departures (views.md §10): the gap between the
/// history card's parts is 8 (the frame's 6 is off the scale); each is checked at the snapped value. Sizes the frame
/// fixes are checked to half a point; sizes text sets, to a point.
@MainActor
struct CPUDetailGeometryTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private func rects(
        _ detail: CPUDetail = CPUDetailSamples.detail(),
        depth: Depth,
        size: CGSize = CPUDetailPreviewContent.first,
        scheme: ColorScheme = .light,
        open: Set<ProcessList.RowID> = []
    ) -> [String: CGRect] {
        WindowCheck.rects(
            of: CPUDetailPreviewContent.content(detail, depth: depth, size: size, open: open),
            scheme: scheme
        )
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    // MARK: The first window

    /// 972 × 708 less the insets: 924 wide from 24 in and 20 down. The now block is 256 wide and the cores card has the
    /// rest, 12 away; the two are as tall as the now block (130: the big number's 38, 8, and four rows of 18 with 4
    /// between).
    @Test(arguments: schemes)
    func `the top row is the now block and the cores card, as tall as each other`(scheme: ColorScheme) {
        let rects = rects(depth: .glance, scheme: scheme)
        expectRect(rects, "top", left: 24, top: 20, width: 924, height: 130, tolerance: 1)
        expectRect(rects, "now", left: 24, top: 20, width: 256, height: 130, tolerance: 1)
        expectRect(rects, "cores", left: 24 + 256 + 12, top: 20, width: 924 - 256 - 12, height: 130, tolerance: 1)
    }

    /// Under the top row 12, the history card, 162 tall: 12, the header's 14, 8, the chart's 96, 8, the time labels'
    /// 12, 12. Then the table, 12 under it, from 4×.
    @Test(arguments: schemes)
    func `the history card and the table follow, 12 apart`(scheme: ColorScheme) {
        let one = rects(depth: .glance, scheme: scheme)
        expectRect(one, "history", left: 24, top: 162, width: 924, height: 162, tolerance: 1)
        #expect(one["table"] == nil, "1× shows no table")
        let four = rects(depth: .detail, scheme: scheme)
        expectRect(four, "history", left: 24, top: 162, width: 924, height: 162, tolerance: 1)
        expectRect(four, "table", left: 24, top: 336, width: 924, height: 222, tolerance: 1)
    }

    @Test func `the page fits the first window at 4 times without scrolling`() throws {
        let table = try part(rects(depth: .detail), "table")
        #expect(table.maxY + WindowLayout.contentInsets.bottom <= CPUDetailPreviewContent.first.height)
    }

    @Test func `the table is not there at 1 times and is there from 4 times`() {
        #expect(rects(depth: .glance)["table"] == nil)
        #expect(rects(depth: .detail)["table"] != nil)
        #expect(rects(depth: .inspect)["table"] != nil)
    }

    // MARK: The now block

    /// The big number is on its own 38 pt line (`stat-xl`), its second line 8 after it; the rows' labels stand in a 96
    /// column and their values 12 after it, each row 18 tall and 4 from the next.
    @Test func `the now block is a big number over four rows`() throws {
        let rects = rects(depth: .glance)
        expectRect(rects, "now.headline", left: 24, top: 20, height: 38, tolerance: 1)
        let value = try part(rects, "now.value")
        let cores = try part(rects, "now.cores")
        #expect(abs(cores.minX - value.maxX - 8) <= 0.5, "the second line is 8 after the big number")
        expectRect(rects, "now.rows", left: 24, top: 66, height: 84, tolerance: 1)
        for (index, name) in ["now.user", "now.system", "now.load", "now.uptime"].enumerated() {
            expectRect(rects, name, left: 24 + 96 + 12, top: 66 + 22 * CGFloat(index), tolerance: 1)
        }
        for name in ["now.user", "now.system", "now.uptime"] {
            expectRect(rects, name, height: 18, tolerance: 1)
        }
    }

    /// The frame's last row, the chip, is left out (decision #40 d); there are four rows, not five.
    @Test func `the chip is not a row`() throws {
        let now = try part(rects(depth: .glance), "now")
        #expect(now.height < 140, "five rows would make the block 152 tall")
    }

    // MARK: The cores

    /// The card pads 12 above and 16 across; its label is 14 tall, then 8, then the bars' area: a 44 well, 4, and the
    /// number's 12. Each well is 20 wide, 8 from the next.
    @Test(arguments: schemes)
    func `a core is a 20 by 44 well with its number under it, 8 from the next`(scheme: ColorScheme) throws {
        let rects = rects(depth: .glance, scheme: scheme)
        expectRect(rects, "cores.area", left: 292 + 16, top: 20 + 12 + 14 + 8, height: 60, tolerance: 1)
        for index in 0 ..< 12 {
            let left = 308 + 28 * CGFloat(index)
            expectRect(rects, "cores.bar.\(index)", left: left, top: 54, width: 20, height: 44)
            expectRect(rects, "cores.number.\(index)", top: 54 + 44 + 4, height: 12, tolerance: 1)
            let bar = try part(rects, "cores.bar.\(index)")
            let number = try part(rects, "cores.number.\(index)")
            #expect(abs(number.midX - bar.midX) <= 0.5, "core \(index + 1)'s number is centered under its well")
        }
    }

    /// With 32 cores the bars and gaps share the room in the frame's proportion, so every core is drawn inside the
    /// card, at the first window and at the smallest.
    /// The content areas of the first window (1180 × 760) and the smallest (960 × 600), less the sidebar and toolbar.
    nonisolated static let sizes = [CGSize(width: 972, height: 708), CGSize(width: 752, height: 548)]

    @Test(arguments: sizes)
    func `thirty-two cores all fit inside the card`(size: CGSize) throws {
        let rects = rects(CPUDetailSamples.veryMuch, depth: .glance, size: size)
        let area = try part(rects, "cores.area")
        let bars = try (0 ..< 32).map { try part(rects, "cores.bar.\($0)") }
        #expect(bars.first?.minX == area.minX)
        #expect(try #require(bars.last).maxX <= area.maxX + 0.5)
        #expect(bars.allSatisfy { $0.width <= 20 && $0.width > 0 })
        let gaps = zip(bars, bars.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps.allSatisfy { $0 > 0 && $0 <= 8.01 })
        // The well and the gap keep the frame's proportion, 20 to 8.
        if size == CPUDetailPreviewContent.minimum {
            #expect(abs(bars[0].width / gaps[0] - 20.0 / 8.0) < 0.01)
        }
    }

    /// A core with no reading has the well's place and size, so the others do not move.
    @Test func `a core with no reading keeps its place`() throws {
        let rects = rects(CPUDetailSamples.veryMuch, depth: .glance)
        let silent = try part(rects, "cores.bar.6")
        let next = try part(rects, "cores.bar.7")
        let before = try part(rects, "cores.bar.5")
        #expect(silent.size == before.size)
        #expect(abs((silent.minX - before.minX) - (next.minX - silent.minX)) <= 0.01)
    }

    // MARK: The history

    @Test(arguments: schemes)
    func `the history card's header, chart and labels are where the frame has them`(scheme: ColorScheme) throws {
        let rects = rects(depth: .glance, scheme: scheme)
        expectRect(rects, "history.header", left: 40, top: 174, width: 924 - 32, height: 14, tolerance: 1)
        expectRect(rects, "history.title", left: 40, tolerance: 0.5)
        // 924 less 16 each side, the 8 gap and the 30 column.
        expectRect(rects, "history.chart", left: 40, top: 196, width: 854, height: 96)
        expectRect(rects, "history.values", left: 40 + 854 + 8, top: 196, width: 30, height: 96)
        expectRect(rects, "history.times", top: 196 + 96 + 8, height: 12, tolerance: 1)
        let title = try part(rects, "history.title")
        let user = try part(rects, "history.key.0")
        let system = try part(rects, "history.key.1")
        #expect(abs(user.minX - title.maxX - 12) <= 0.5, "the keys are 12 after the title")
        #expect(abs(system.minX - user.maxX - 12) <= 0.5, "and 12 apart")
        let peak = try part(rects, "history.peak")
        #expect(abs(peak.maxX - (24 + 924 - 16)) <= 0.5, "the peak ends at the card's padding")
    }

    /// Five labels from the window's start to "now": the first starts at the chart's left edge, the last ends at its
    /// right edge, and each between is centered where its time falls.
    @Test func `the five time labels sit where their times fall across the chart`() throws {
        let rects = rects(depth: .glance)
        let chart = try part(rects, "history.chart")
        let labels = try (0 ..< 5).map { try part(rects, "history.time.\($0)") }
        #expect(abs(labels[0].minX - chart.minX) <= 0.5)
        #expect(abs(labels[4].maxX - chart.maxX) <= 0.5)
        for index in 1 ..< 4 {
            let wanted = chart.minX + chart.width * CGFloat(index) / 4
            #expect(abs(labels[index].midX - wanted) <= 0.5, "label \(index) is centered at \(wanted)")
        }
        #expect(labels.allSatisfy { $0.height <= 12.5 })
    }

    /// The chart's grid is a line across its middle and one along its bottom, as the frame's: the value labels stand at
    /// the top, the middle and the bottom of the same 96.
    @Test func `the value labels run from the chart's top to its bottom`() throws {
        let rects = rects(depth: .glance)
        let chart = try part(rects, "history.chart")
        let values = try part(rects, "history.values")
        #expect(values.minY == chart.minY && values.maxY == chart.maxY)
    }

    // MARK: Under the chart

    /// Under the time labels only: where a record begins, what a break is and that nothing has been recorded yet.
    @Test func `the sentences under the chart are in the card, under the time labels`() throws {
        let week = rects(CPUDetailSamples.detail(.last7Days), depth: .glance)
        let card = try part(week, "history")
        let times = try part(week, "history.times")
        let sentence = try part(week, "history.breakExplanation")
        #expect(sentence.minY >= times.maxY + 4 - 0.5)
        #expect(sentence.maxY <= card.maxY - 12 + 0.5)
        #expect(rects(depth: .glance)["history.breakExplanation"] == nil, "no break, no sentence")

        let empty = rects(CPUDetailSamples.collecting, depth: .glance)
        let collecting = try part(empty, "history.collecting")
        let caption = try part(empty, "history.caption")
        #expect(try collecting.minY >= part(empty, "history.times").maxY + 4 - 0.5)
        #expect(caption.minY >= collecting.maxY)
        #expect(try caption.maxY <= part(empty, "history").maxY - 12 + 0.5)
    }

    // MARK: The table

    /// B17's table: the bar column is 160 wide and 6 tall, 12 before CPU; no memory column. The pid, from 16×, ends
    /// where the Processes column does: 12 + 28 + 12 + 64 + 12 + 64 + 12 + 160 + 12 from the table's right edge.
    @Test func `the table's bar is 160 wide and the pid stands in the Processes column`() throws {
        let rects = rects(depth: .inspect, open: [SystemSamples.app("Claude Code")])
        let right: CGFloat = 24 + 924
        let bar = try part(rects, "table.row.0.bar")
        #expect(abs(bar.width - 160) <= 0.5)
        #expect(abs(bar.height - 6) <= 0.5)
        #expect(abs(bar.maxX - (right - 12 - 28 - 12 - 64 - 12 - 64 - 12)) <= 0.5)
        let pid = try part(rects, "table.pid.47102")
        #expect(abs(pid.maxX - (right - 12 - 28 - 12 - 64 - 12 - 64 - 12 - 160 - 12)) <= 1)
        #expect(pid.width <= 80)
    }

    /// The headers stand over their columns, from the table's right padding in: the chevron's 28 and 12, then each
    /// column and its 12. B17 has no memory column; the overview, whose columns these tests keep, has.
    @Test func `the headers stand over their columns, with no memory in the CPU detail`() {
        let cpuDetail = rects(depth: .detail)
        let end: CGFloat = 24 + 924 - 12 - 28 - 12
        expectRect(cpuDetail, "table.header.power", width: 64, right: end)
        expectRect(cpuDetail, "table.header.cpu", width: 64, right: end - 64 - 12)
        expectRect(cpuDetail, "table.header.processes", width: 80, right: end - 64 - 12 - 64 - 12 - 160 - 12)
        #expect(cpuDetail["table.header.memory"] == nil, "no memory column")

        let overview = WindowCheck.rects(
            of: SystemPreviewContent.content(SystemSamples.overview(), depth: .detail),
            scheme: .light
        )
        expectRect(overview, "table.header.power", width: 64, right: end)
        expectRect(overview, "table.header.memory", width: 72, right: end - 64 - 12)
        expectRect(overview, "table.header.cpu", width: 64, right: end - 64 - 12 - 72 - 12)
        expectRect(overview, "table.header.processes", width: 80, right: end - 64 - 12 - 72 - 12 - 64 - 12)
    }

    /// Every row, the title, the header and the coverage line are the overview's: 28 tall, the card 222 at 4×.
    @Test func `the table's rows are 28 tall`() {
        let rects = rects(depth: .detail)
        for index in 0 ..< 5 {
            expectRect(rects, "table.row.\(index)", left: 24, top: 336 + 26 + 28 + 28 * CGFloat(index), height: 28)
        }
        expectRect(rects, "table.coverage", height: 28)
    }

    /// An app that is open shows its processes under it, 28 each.
    @Test func `an app that is open shows its processes under it`() throws {
        let open = SystemSamples.tableOpen
        let rects = rects(depth: .detail, open: open)
        let claude = try part(rects, "table.row.0")
        #expect(rects["table.process.47102"]?.minY == claude.maxY)
        expectRect(rects, "table", height: 222 + 4 * 28 + 4 * 28 + 28)
    }

    // MARK: The smallest window

    @Test(arguments: schemes)
    func `the smallest window keeps the block and narrows the cards`(scheme: ColorScheme) {
        let size = CPUDetailPreviewContent.minimum
        let rects = rects(depth: .detail, size: size, scheme: scheme)
        expectRect(rects, "top", left: 24, top: 20, width: 704, height: 130, tolerance: 1)
        expectRect(rects, "now", left: 24, width: 256)
        expectRect(rects, "cores", left: 292, width: 704 - 268)
        expectRect(rects, "history", left: 24, top: 162, width: 704, height: 162, tolerance: 1)
        expectRect(rects, "history.chart", left: 40, width: 704 - 32 - 8 - 30, height: 96)
        expectRect(rects, "table", left: 24, top: 336, width: 704)
    }

    // MARK: States (F7)

    /// Loading and unavailable pages hold the size of a loaded one, so nothing jumps when the values arrive.
    @Test(arguments: [CPUDetailPreviewContent.State.loading, .unavailable, .empty])
    func `a page in a state is as tall as a loaded one`(state: CPUDetailPreviewContent.State) throws {
        let loaded = rects(depth: .detail)
        let rects = rects(state.detail, depth: .detail)
        for name in ["top", "now", "cores"] {
            expectRect(rects, name, top: loaded[name]?.minY, width: loaded[name]?.width, height: loaded[name]?.height)
        }
        // The empty state has one sentence more under its chart; the others have the same card.
        let wanted = loaded["history"]?.height ?? 0
        let extra: CGFloat = state == .empty ? 8 + 18 + 4 + 14 : 0
        #expect(try abs(part(rects, "history").height - (wanted + extra)) <= 2)
    }

    @Test func `loading puts skeletons where the figures and the chart will be`() {
        let rects = rects(CPUDetailSamples.loading, depth: .detail)
        expectRect(rects, "now.value", width: 96, height: 30)
        expectRect(rects, "history.chart", height: 96 + 8 + 12, tolerance: 1)
        #expect(rects["cores.bar.0"] == nil, "no well that could be read as a core at zero")
        expectRect(rects, "cores.area", height: 60, tolerance: 1)
    }

    @Test func `the very much state has all its cores, rows and processes in the page`() {
        let rects = rects(CPUDetailSamples.veryMuch, depth: .inspect, open: SystemSamples.tableOpen)
        #expect((0 ..< 32).allSatisfy { rects["cores.bar.\($0)"] != nil })
        #expect(rects["table.pid.47102"] != nil)
        #expect(rects["table.pid.744"] != nil)
    }
}
