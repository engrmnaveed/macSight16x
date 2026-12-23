// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The System overview laid out against the numbers of the frames B16 and F7 (`docs/design/handoff`), in light and
/// dark, at the first window's content (972 × 708) and the smallest's (752 × 548).
///
/// From B16: a panel pads 12 across and 10 above and below, 6 between its header, chart and list, its header is 26, its
/// chart 56 and a row of its list 28 with its line inside; panels are in equal columns 12 apart; the table's rows are
/// 28 with a 28 pt header, and it takes the last row's empty cells or a row of its own. Departures (views.md §6): the
/// padding above and below is 8 and the gap inside a panel 8 (the frame's 10 and 6 are off the scale); each is checked
/// at the snapped value. Sizes the frame fixes are checked to half a point; sizes text sets, to a point.
@MainActor
struct SystemGeometryTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    private func rects(
        _ overview: SystemOverview = SystemSamples.overview(),
        depth: Depth,
        size: CGSize = SystemPreviewContent.first,
        scheme: ColorScheme = .light,
        open: Set<ProcessList.RowID> = []
    ) -> [String: CGRect] {
        WindowCheck.rects(
            of: SystemPreviewContent.content(overview, depth: depth, size: size, open: open),
            scheme: scheme
        )
    }

    /// The calm overview of a Mac on which neither the sensors nor the GPU can be read: five panels.
    private static let five = SystemSamples.overview(sensors: nil, gpu: nil)

    // MARK: The first window

    /// 972 × 708 less the insets: the grid is 924 wide from 24 in and 20 down, three columns of 300 and 12 apart. The
    /// Sensors panel says when it is read, a 14 pt line and its gap more than the others, so its row is 220.
    @Test(arguments: schemes)
    func `three columns of 300 fill the first window's content`(scheme: ColorScheme) throws {
        let rects = rects(depth: .glance, scheme: scheme)
        expectRect(rects, "grid", left: 24, top: 20, width: 924)
        for (name, left) in [("cpu", 24.0), ("memory", 336), ("network", 648)] {
            expectRect(rects, "panel.\(name)", left: left, top: 20, width: 300, height: 198)
        }
        for (name, left) in [("disk", 24.0), ("battery", 336), ("sensors", 648)] {
            expectRect(rects, "panel.\(name)", left: left, top: 230, width: 300, height: 220)
        }
        // The GPU panel has no list: 8, the header's 26, 8, the chart's 56, 8.
        expectRect(rects, "panel.gpu", left: 24, top: 462, width: 300, height: 106)
        #expect(rects["table"] == nil, "1× shows the panels only")
        let line = try #require(rects["undocumentedParts"])
        #expect(line.maxY + WindowLayout.contentInsets.bottom <= SystemPreviewContent.first.height, "1× never scrolls")
    }

    /// Inside the Sensors panel: the header and the chart where its neighbors have them, 8, the 14 pt line, 8, three
    /// 28 pt rows, 8; from 4× five rows more.
    @Test func `the Sensors panel is a header, a chart, when it is read, and its rows`() {
        let glance = rects(depth: .glance)
        expectRect(glance, "panel.sensors.header", left: 660, top: 238, height: 26)
        expectRect(glance, "panel.sensors.chart", left: 660, top: 272, width: 276, height: 56)
        expectRect(glance, "panel.sensors.readingLine", left: 660, top: 336, height: 14, tolerance: 1)
        expectRect(glance, "panel.sensors.readings", left: 660, top: 358, width: 276, height: 84)
        #expect(glance["panel.sensors.reading.fan.1"] == nil)
        #expect(glance["panel.sensors.reading.power.processor"] == nil)
        let detail = rects(depth: .detail)
        expectRect(detail, "panel.sensors.readings", top: 358, height: 8 * 28)
        expectRect(detail, "panel.sensors", height: 220 + 5 * 28)
        #expect(detail["panel.sensors.missing"] == nil)
    }

    /// F7, unavailable: the fans' sentence under the rows, 8 below them, in its dashed box.
    @Test func `the fans that cannot be read are said under the rows`() throws {
        let rects = rects(SystemSamples.unavailable, depth: .glance)
        let rows = try #require(rects["panel.sensors.readings"])
        expectRect(rects, "panel.sensors.missing", left: rows.minX, top: rows.maxY + 8, width: rows.width)
        let panel = try #require(rects["panel.sensors"])
        let note = try #require(rects["panel.sensors.missing"])
        #expect(note.maxY + 8 <= panel.maxY + 0.5)
        #expect(rects["panel.gpu"] == nil)
    }

    /// With nothing but the fans there is no chart, and nothing is drawn where it would be.
    @Test func `without a temperature the Sensors panel is its header, and the fans from 4 times`() {
        let none = SystemSamples.unavailable(.celsius)
        let fans = SystemSensorsPanel(
            hottest: SystemMetricLine(none), ssd: none, battery: none, otherSensors: none,
            fans: SystemSamples.fans(2350, 2330), power: nil
        )
        let overview = SystemSamples.overview(sensors: fans)
        let glance = rects(overview, depth: .glance)
        expectRect(glance, "panel.sensors.header", top: 238, height: 26)
        for part in ["chart", "readingLine", "readings", "header.value"] {
            #expect(glance["panel.sensors.\(part)"] == nil, "\(part)")
        }
        expectRect(rects(overview, depth: .detail), "panel.sensors.readings", top: 272, height: 56)
    }

    /// Said once, under the grid, while one of the two panels is drawn.
    @Test func `the line about undocumented parts is there with Sensors or GPU and gone without both`() throws {
        let either = [
            SystemSamples.overview(),
            SystemSamples.overview(sensors: SystemSamples.sensors(), gpu: nil),
            SystemSamples.overview(sensors: nil),
        ]
        for overview in either {
            let rects = rects(overview, depth: .glance)
            let grid = try #require(rects["grid"])
            expectRect(rects, "undocumentedParts", left: 24, top: grid.maxY + 12, height: 14, tolerance: 1)
        }
        #expect(rects(Self.five, depth: .glance)["undocumentedParts"] == nil)
    }

    /// Inside a panel: 8 down, the 26 pt header, 8, the 56 pt chart, 8, three 28 pt rows, 8 (198 in all).
    @Test(arguments: schemes)
    func `a panel is a header, a chart and three rows`(scheme: ColorScheme) {
        let rects = rects(depth: .glance, scheme: scheme)
        expectRect(rects, "panel.cpu.header", left: 36, top: 28, height: 26)
        expectRect(rects, "panel.cpu.chart", left: 36, top: 62, width: 276, height: 56)
        expectRect(rects, "panel.cpu.users", left: 36, top: 126, width: 276, height: 84)
        // The second row of panels is the same, 210 further down.
        expectRect(rects, "panel.disk.chart", left: 36, top: 272, width: 276, height: 56)
        expectRect(rects, "panel.disk.users", left: 36, top: 336, width: 276, height: 84)
    }

    /// Cards in a row are as tall as the tallest, so their edges line up; the network panel has a sentence and no list
    /// and still stands as tall as its neighbors.
    @Test func `cards in a row are as tall as each other`() {
        let rects = rects(depth: .glance)
        for name in ["cpu", "memory", "network"] {
            expectRect(rects, "panel.\(name)", top: 20, height: 198)
        }
        expectRect(rects, "panel.network.users", top: 126, height: 36, tolerance: 1)
    }

    @Test func `the keys lead the chart's top left corner, 12 apart`() throws {
        let rects = rects(depth: .glance)
        let first = try #require(rects["panel.network.key.0"])
        let second = try #require(rects["panel.network.key.1"])
        expectRect(rects, "panel.network.key.0", left: 660, top: 62, height: 14, tolerance: 1)
        #expect(abs(second.minX - first.maxX - 12) <= 0.5, "the keys are 12 apart")
        expectRect(rects, "panel.disk.key.0", left: 36, top: 272, height: 14, tolerance: 1)
        #expect(rects["panel.cpu.key.0"] == nil, "a chart of one line has no key")
    }

    /// The disk's bar of used space is 6 tall, fills what is left of the header's line, and ends at the panel's inner
    /// edge.
    @Test func `the disk's bar fills the rest of its header`() throws {
        let rects = rects(depth: .glance)
        let bar = try #require(rects["panel.disk.bar"])
        #expect(abs(bar.height - 6) <= 0.5)
        #expect(abs(bar.maxX - 312) <= 0.5)
        #expect(bar.width >= 32, "no less than the frame's 32")
    }

    // MARK: The table

    /// Five panels at three columns leave one cell, so the table takes a row of its own: 440 down (20 + 198 + 12 +
    /// 198 + 12), 924 wide. Its title row is 8 + 14 + 4, its header 28, each row 28, the coverage row 28.
    @Test(arguments: schemes)
    func `the table takes a row of its own under five panels`(scheme: ColorScheme) {
        let rects = rects(Self.five, depth: .detail, scheme: scheme)
        expectRect(rects, "table", left: 24, top: 440, width: 924, height: 222)
        expectRect(rects, "table.title", top: 440, height: 26, tolerance: 1)
        expectRect(rects, "table.header", left: 24, top: 466, width: 924, height: 28)
        for index in 0 ..< 5 {
            expectRect(rects, "table.row.\(index)", left: 24, top: 494 + 28 * CGFloat(index), width: 924, height: 28)
        }
        expectRect(rects, "table.coverage", top: 634, height: 28)
    }

    /// Words are text and only a count is a number: "Your processes" is set in `caption`, as wide as the same words
    /// drawn alone in `caption` (a mono face would be wider), and the count "214" in `data`, as wide as the same
    /// figure drawn alone in `data`. A change of either style fails here.
    @Test(arguments: schemes)
    func `the coverage line sets its words in text and its count in numbers`(scheme: ColorScheme) throws {
        let rects = rects(depth: .detail, scheme: scheme)
        let alone = WindowCheck.rects(
            of: VStack(alignment: .leading) {
                Text(verbatim: "Your processes").sightType(.caption).fixedSize().frameProbe("words")
                Text(verbatim: "Your processes").sightType(.data).fixedSize().frameProbe("wordsInData")
                Text(verbatim: "214").sightType(.data).fixedSize().frameProbe("count")
            },
            scheme: scheme
        )
        let words = try #require(alone["words"])
        let wordsInData = try #require(alone["wordsInData"])
        #expect(wordsInData.width - words.width > 20, "the two styles must differ enough to tell apart")
        expectRect(rects, "table.coverage.scope.value", width: words.width, height: words.height)
        expectRect(rects, "table.coverage.notReadable.value", width: alone["count"]?.width)
    }

    /// Two rows of panels and the table fit the first window without scrolling at 4×: 662 of 708, with the 20 pt inset
    /// below.
    @Test func `at 4 times the table fits the first window under five panels`() throws {
        let table = try #require(rects(Self.five, depth: .detail)["table"])
        #expect(table.maxY + WindowLayout.contentInsets.bottom <= SystemPreviewContent.first.height)
    }

    /// Seven panels leave two cells, which the table takes, beside the GPU panel (B16's frame) and as tall as it. The
    /// Sensors panel's eight rows put it 602 down, so in the first window its first rows show and the rest scrolls.
    @Test(arguments: schemes)
    func `seven panels leave the table beside the GPU panel`(scheme: ColorScheme) {
        let rects = rects(depth: .detail, scheme: scheme)
        expectRect(rects, "panel.gpu", left: 24, top: 602, width: 300, height: 222)
        expectRect(rects, "table", left: 336, top: 602, width: 612, height: 222)
    }

    @Test func `the table is not there at 1 times and is there from 4 times`() {
        #expect(rects(depth: .glance)["table"] == nil)
        #expect(rects(depth: .detail)["table"] != nil)
        #expect(rects(depth: .inspect)["table"] != nil)
    }

    /// An app that is open shows its processes under it, 28 each, and "N more" in a row of its own.
    @Test func `an open app shows its processes under it`() throws {
        let open = SystemSamples.tableOpen
        let rects = rects(Self.five, depth: .detail, open: open)
        let claude = try #require(rects["table.row.0"])
        #expect(rects["table.process.47102"]?.minY == claude.maxY)
        for pid in [47102, 47388, 47533, 47240] {
            expectRect(rects, "table.process.\(pid)", left: 24, width: 924, height: 28)
        }
        // Claude Code: four processes. Xcode: four and a row of "2 more".
        expectRect(rects, "table", height: 222 + 4 * 28 + 4 * 28 + 28)
    }

    /// From 16× a process's row says its pid, "PID 47102", in the Processes column; at 4× it does not.
    @Test func `a pid is shown from 16 times and not before`() throws {
        let open: Set<ProcessList.RowID> = [SystemSamples.app("Claude Code")]
        #expect(rects(depth: .detail, open: open)["table.pid.47102"] == nil)
        let inspect = rects(depth: .inspect, open: open)
        let pid = try #require(inspect["table.pid.47102"])
        let process = try #require(inspect["table.process.47102"])
        #expect(abs(pid.midY - process.midY) <= 0.5)
        // The Processes column is 80 wide, 12 before the CPU column: its right edge is 12 + 64 + 12 + 72 + 12 + 64 +
        // 12 + 28 + 12 from the right edge of the table.
        #expect(abs(pid.maxX - (24 + 924 - 12 - 28 - 12 - 64 - 12 - 72 - 12 - 64 - 12)) <= 1)
        #expect(pid.width <= 80)
    }

    /// Four panels (a desktop Mac) leave two cells in the last row: the table spans them, beside the disk panel, and
    /// stands as tall as it.
    @Test func `four panels leave the table beside the last panel`() {
        let rects = rects(SystemSamples.veryLittle, depth: .detail)
        expectRect(rects, "panel.disk", left: 24, top: 182, width: 300)
        expectRect(rects, "table", left: 336, top: 182, width: 612, height: rects["panel.disk"]?.height)
    }

    // MARK: The smallest window

    /// At 960 the grid goes to two columns of 346; panels keep their order and the table takes a full row.
    @Test(arguments: schemes)
    func `the smallest window has two columns and the table takes a full row`(scheme: ColorScheme) throws {
        let rects = rects(depth: .detail, size: SystemPreviewContent.minimum, scheme: scheme)
        expectRect(rects, "grid", left: 24, top: 20, width: 704)
        expectRect(rects, "panel.cpu", left: 24, top: 20, width: 346)
        expectRect(rects, "panel.memory", left: 382, top: 20, width: 346)
        expectRect(rects, "panel.network", left: 24, width: 346)
        expectRect(rects, "panel.disk", left: 382, width: 346)
        expectRect(rects, "panel.battery", left: 24, width: 346)
        expectRect(rects, "panel.sensors", left: 382, width: 346)
        expectRect(rects, "panel.gpu", left: 24, width: 346)
        let gpu = try #require(rects["panel.gpu"])
        expectRect(rects, "table", left: 24, top: gpu.maxY + 12, width: 704)
    }

    // MARK: States

    @Test func `a notice stands above the grid, 36 tall and 12 above the first row`() {
        let rects = rects(SystemSamples.offline, depth: .glance)
        expectRect(rects, "notice", left: 24, top: 20, width: 924, height: 36)
        expectRect(rects, "panel.cpu", top: 56 + 12)
    }

    /// Loading panels hold the size of loaded ones, so nothing jumps when the values arrive. From 4× the Sensors panel
    /// grows by its fans and powers when they answer: how many fans there are is not known before.
    @Test func `a skeleton panel is as tall as a loaded one`() {
        let loaded = rects(depth: .glance)
        let loading = rects(SystemSamples.loading, depth: .glance)
        for name in SystemPanelKind.allCases.map(\.rawValue) {
            expectRect(
                loading,
                "panel.\(name)",
                left: loaded["panel.\(name)"]?.minX,
                top: loaded["panel.\(name)"]?.minY,
                width: loaded["panel.\(name)"]?.width,
                height: loaded["panel.\(name)"]?.height
            )
        }
        expectRect(loading, "panel.cpu.chart", height: 56)
    }

    @Test func `the sentence of the empty state is under the grid`() throws {
        let rects = rects(SystemSamples.collecting, depth: .glance, size: CGSize(width: 972, height: 1000))
        let grid = try #require(rects["grid"])
        let sentence = try #require(rects["collecting"])
        expectRect(rects, "collecting", left: 24, top: grid.maxY + 12, height: 18, tolerance: 1)
        #expect(sentence.width > 200)
    }

    @Test func `the break sentence is under the grid and only while a chart has a break`() throws {
        #expect(rects(depth: .glance)["breakExplanation"] == nil)
        let week = rects(SystemSamples.overview(.last7Days), depth: .glance, size: CGSize(width: 972, height: 1000))
        let grid = try #require(week["grid"])
        expectRect(week, "breakExplanation", left: 24, top: grid.maxY + 12, height: 14, tolerance: 1)
    }

    /// The window is taller than the window's content area when the overview is, and scrolls: the whole height is what
    /// the overview needs.
    @Test func `the whole overview at 16 times is taller than the first window`() throws {
        let whole = WindowCheck.rects(of: SystemPreviewContent.overview(depth: .inspect))
        let table = try #require(whole["table"])
        #expect(table.maxY > SystemPreviewContent.first.height - WindowLayout.contentInsets.bottom)
    }
}
