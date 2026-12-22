// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The CPU and memory dropdowns laid out against the numbers of the frames A7a and A7b (`docs/design/handoff`).
///
/// From the frames: the content is 348 wide, as Glance's; the header is 56 with a 1 pt line under it; a section has
/// 8 above and below and 12 at the sides; the chart is 72 tall beside a 30 pt column of axis labels; under it the
/// span's start, the legend and "now" are 12 apart, as are the legend's keys (A7a; A7b's 10 is off the scale); a row
/// is 28 with its top line inside it (`.tr`, `box-sizing: border-box`); the per-core bars are 32 with their baseline;
/// the installed memory bar is 10, with 8 above and below and a line on top. Departures (views.md §6): without the
/// range switch the chart's title row is 14, not 34; the gaps of 6 under the title and beside the axis are 8 and 4;
/// the back button, which no frame draws, leads the header 8 in; what a list covers takes a row a line. Sizes the
/// frame fixes are checked to half a point; sizes text sets, to a point.
@MainActor
struct DropdownGeometryTests {
    /// A dropdown drawn whole, as the previews draw it.
    private func rects(_ view: some View, scheme: ColorScheme = .light) -> [String: CGRect] {
        FrameCheck.rects(of: view.environment(\.dropdownHeightLimit, .infinity), scheme: scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the CPU dropdown matches A7a, region by region`(scheme: ColorScheme) {
        let rects = rects(DropdownPreviewContent.cpu(), scheme: scheme)
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "header.back", left: 8, top: 14, width: 28, height: 28)
        expectRect(rects, "header.title", left: 48, height: 20, tolerance: 1)
        expectRect(rects, "header.value", height: 26, right: 336, tolerance: 1)
        expectRect(rects, "middle", left: 0, top: 57, width: 348)
        // The chart: 8 + 14 + 8 + 72 + 2 + 14 + 8 = 126.
        expectRect(rects, "chart", left: 0, top: 57, width: 348, height: 126)
        expectRect(rects, "chart.title", left: 12, top: 65, height: 14, tolerance: 1)
        expectRect(rects, "chart.plot", left: 12, top: 87, width: 290, height: 72)
        // The time axis with the 2 above it, as wide as the chart and its axis labels.
        expectRect(rects, "chart.axis", left: 12, top: 159, width: 324, height: 16, tolerance: 1)
        // The breakdown, under a line: the cores' block (8 + 14 + 4 + 32 + 8 = 66), then two rows.
        expectRect(rects, "breakdown", left: 0, top: 184, width: 348, height: 122, tolerance: 1)
        expectRect(rects, "cores", top: 184, height: 66, tolerance: 1)
        expectRect(rects, "cores.bars", left: 12, top: 210, width: 324, height: 32, tolerance: 1)
        expectRect(rects, "userAndSystem", left: 0, top: 250, width: 348, height: 28, tolerance: 1)
        expectRect(rects, "loadAndUptime", left: 0, top: 278, width: 348, height: 28, tolerance: 1)
        // The top users, under a line: a 26 pt heading, then 28 pt rows: Xcode open with four processes and "3 more",
        // four more rows, what the list covers in two rows, and what it does not account for.
        expectRect(rects, "topUsers", left: 0, top: 307, width: 348, height: 390, tolerance: 1)
        expectRect(rects, "topUsers.coverage.0", left: 0, top: 613, width: 348, height: 28, tolerance: 1)
        expectRect(rects, "topUsers.coverage.1", left: 0, top: 641, width: 348, height: 28, tolerance: 1)
        expectRect(rects, "topUsers.notInList", left: 0, top: 669, width: 348, height: 28, tolerance: 1)
        #expect(rects["topUsers.coverage.2"] == nil, "every process has a figure in the sample")
        // The footer, 44 under its line, with "Open System" at its right, 8 in.
        expectRect(rects, "footer", left: 0, top: 698, width: 348, height: 44, tolerance: 1)
        expectRect(rects, "footer.openSystem", top: 706, height: 28, right: 340, tolerance: 1)
        #expect(FrameCheck.size(of: DropdownPreviewFrame(scheme: scheme) { DropdownPreviewContent.cpu() })
            == CGSize(width: 348, height: 742))
    }

    @Test func `the memory dropdown matches A7b, region by region`() {
        let rects = rects(DropdownPreviewContent.memory())
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "chart", left: 0, top: 57, width: 348, height: 126)
        // Pressure has no line above it; the bar of installed memory is 1 + 8 + 10 + 8; then two rows of parts.
        expectRect(rects, "breakdown", left: 0, top: 184, width: 348, height: 111, tolerance: 1)
        expectRect(rects, "pressure", left: 0, top: 184, width: 348, height: 28, tolerance: 1)
        expectRect(rects, "partsBar", left: 0, top: 212, width: 348, height: 27, tolerance: 1)
        expectRect(rects, "topUsers", left: 0, top: 296, width: 348, height: 334, tolerance: 1)
        #expect(rects["topUsers.notInList"] == nil, "memory has no figure for what the list leaves out")
        expectRect(rects, "footer", left: 0, top: 631, width: 348, height: 44, tolerance: 1)
        #expect(FrameCheck.size(of: DropdownPreviewFrame(scheme: .light) { DropdownPreviewContent.memory() })
            == CGSize(width: 348, height: 675))
    }

    /// Under the chart, the span's start, the legend's room and "now" are 12 apart, the legend centered in its room,
    /// and the keys 12 apart (A7a's gaps, for A7b too).
    @Test(arguments: [("cpu", 2), ("memory", 3)])
    func `the legend's keys and the time axis are 12 apart`(name: String, keys: Int) throws {
        let rects = name == "cpu" ? rects(DropdownPreviewContent.cpu()) : rects(DropdownPreviewContent.memory())
        let start = try #require(rects["chart.start"])
        let legend = try #require(rects["chart.legend"])
        let legendRoom = try #require(rects["chart.legendRoom"])
        let now = try #require(rects["chart.now"])
        let gap = SightSpacing.space3
        #expect(abs(legendRoom.minX - start.maxX - gap) <= 0.5, "the legend's room starts after the start")
        #expect(abs(now.minX - legendRoom.maxX - gap) <= 0.5, "now starts after the legend's room")
        #expect(legend.minX >= legendRoom.minX - 0.5 && legend.maxX <= legendRoom.maxX + 0.5, "the legend fits")
        let room = (left: legend.minX - start.maxX, right: now.minX - legend.maxX)
        #expect(abs(room.left - room.right) <= 0.5, "the legend is centered between the start and now: \(room)")
        for index in 1 ..< keys {
            let (before, after) = try (#require(rects["chart.key.\(index - 1)"]), #require(rects["chart.key.\(index)"]))
            #expect(abs(after.minX - before.maxX - gap) <= 0.5, "keys \(index - 1) and \(index)")
        }
    }

    /// A state without a value keeps its value's line, so a region does not move when its state changes. The one
    /// exception is the bar of installed memory: a bar that cannot be drawn leaves no empty band.
    @Test func `the states take the same rows`() {
        let rects = rects(DropdownPreviewContent.cpuStates())
        expectRect(rects, "header.value", height: 26, tolerance: 1)
        expectRect(rects, "chart", top: 57, height: 126)
        expectRect(rects, "userAndSystem", top: 250, height: 28, tolerance: 1)
        expectRect(rects, "loadAndUptime", top: 278, height: 28, tolerance: 1)
        // Covers, Could not be read, and Not measured yet: a row each.
        expectRect(rects, "topUsers.coverage.2", left: 0, width: 348, height: 28, tolerance: 1)
        let memory = self.rects(DropdownPreviewContent.memoryStates())
        expectRect(memory, "pressure", top: 184, height: 28, tolerance: 1)
        #expect(memory["partsBar"] == nil, "no bar, no band: compressed is unavailable")
        // Pressure, then the two rows of parts: 28 + 28 + 28.
        expectRect(memory, "breakdown", top: 184, height: 84, tolerance: 1)
    }

    /// Past 640 pt the middle scrolls between the header and the footer, which stay where they are (A4).
    @Test func `a tall dropdown stops at 640 and keeps its header and footer`() {
        let view = CPUDropdownView(DropdownSamples.cpu, open: DropdownSamples.cpuOpen, onBack: {}, onOpenSystem: {})
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 640))
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "header", top: 0, height: 56)
        expectRect(rects, "middle", top: 57, height: 538)
        expectRect(rects, "footer", left: 0, top: 596, width: 348, height: 44)
        expectRect(rects, "footer.openSystem", top: 604, height: 28, right: 340, tolerance: 1)
    }

    /// A short dropdown is as tall as its content: the limit adds nothing. With no row open, A7b is 630 less the four
    /// rows of Xcode's processes.
    @Test func `a short dropdown is its own height`() {
        let view = MemoryDropdownView(DropdownSamples.memory)
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 518))
        let rects = FrameCheck.rects(of: view)
        #expect(rects["header.back"] == nil, "no back button without somewhere to go back to")
        expectRect(rects, "header.title", left: 12, tolerance: 1)
    }
}
