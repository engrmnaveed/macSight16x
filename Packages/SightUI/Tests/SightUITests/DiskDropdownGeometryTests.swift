// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The disk dropdown laid out against the numbers of the frame A7d (`docs/design/handoff`).
///
/// From the frame: the content is 348 wide, as Glance's; the header is 56 with a 1 pt line under it; the chart is 72
/// tall beside a 30 pt column of axis labels (126 with its title and time axis); a volume is a row with 8 above and
/// below and 12 at the sides, its line 18 tall, 4 between the line and its 10 pt bar, and a 1 pt line between two
/// volumes; the read and write row is 28 with its top line inside it (`.tr`). Departures (views.md §6.8): without the
/// range switch the chart's title row is 14, not 34; the gaps of 6 under the title and beside the axis are 8 and 4;
/// the back button, which no frame draws, leads the header 8 in; the health row is left out; what a list covers takes
/// a row a line, and a row of top users has no bar. Sizes the frame fixes are checked to half a point; sizes text
/// sets, to a point.
@MainActor
struct DiskDropdownGeometryTests {
    private typealias Fixture = DiskDropdownFixture

    /// A dropdown drawn whole, as the previews draw it.
    private func rects(_ view: some View, scheme: ColorScheme = .light) -> [String: CGRect] {
        FrameCheck.rects(of: view.environment(\.dropdownHeightLimit, .infinity), scheme: scheme)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the disk dropdown matches A7d, region by region`(scheme: ColorScheme) {
        let rects = rects(DiskDropdownPreviewContent.disk(), scheme: scheme)
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "header.back", left: 8, top: 14, width: 28, height: 28)
        expectRect(rects, "header.title", left: 48, height: 20, tolerance: 1)
        expectRect(rects, "header.value", height: 26, right: 336, tolerance: 1)
        expectRect(rects, "middle", left: 0, top: 57, width: 348)
        // The chart: 8 + 14 + 8 + 72 + 2 + 14 + 8 = 126.
        expectRect(rects, "chart", left: 0, top: 57, width: 348, height: 126)
        expectRect(rects, "chart.plot", left: 12, top: 87, width: 290, height: 72)
        // The volumes and the two rates, under a line: 48 + 1 + 48 for two volumes, then a 28 pt row.
        expectRect(rects, "breakdown", left: 0, top: 184, width: 348, height: 125, tolerance: 1)
        expectRect(rects, "volumes", left: 0, top: 184, width: 348, height: 97, tolerance: 1)
        expectRect(rects, "volume.0", left: 0, top: 184, width: 348, height: 48, tolerance: 1)
        expectRect(rects, "volume.1", left: 0, top: 233, width: 348, height: 48, tolerance: 1)
        expectRect(rects, "rates", left: 0, top: 281, width: 348, height: 28, tolerance: 1)
        // The top users, under a line: a 26 pt heading, then 28 pt rows: Xcode open with three processes and three
        // more rows, and what the list covers in two rows. Disk has no "Not in this list".
        expectRect(rects, "topUsers", left: 0, top: 310, width: 348, height: 278, tolerance: 1)
        #expect(rects["topUsers.notInList"] == nil, "disk has no figure for what the list leaves out")
        #expect(rects["topUsers.coverage.2"] == nil, "every process has a figure in the sample")
        #expect(rects["footer"] == nil, "no footer until it is given somewhere to go")
        #expect(rects["health"] == nil, "no health row: no source gives it (decision #40 d)")
        #expect(FrameCheck.size(of: DropdownPreviewFrame(scheme: scheme) { DiskDropdownPreviewContent.disk() })
            == CGSize(width: 348, height: 588))
    }

    /// A volume's bar is 10 tall and as wide as its row less 12 each side, 4 under the line (A7d: `.hbar.tall`).
    @Test func `a volume's bar is 10 tall with 4 above it and 8 below`() {
        let rects = rects(DiskDropdownPreviewContent.disk())
        expectRect(rects, "volume.0.bar", left: 12, top: 184 + 8 + 18 + 4, width: 324, height: 10, tolerance: 1)
        expectRect(rects, "volume.1.bar", left: 12, top: 233 + 8 + 18 + 4, width: 324, height: 10, tolerance: 1)
        let (row, bar) = (rects["volume.1"], rects["volume.1.bar"])
        #expect(abs((row?.maxY ?? 0) - (bar?.maxY ?? 0) - 8) <= 1, "8 below the bar")
    }

    /// A volume's line is as wide as it is, 12 in from the right; "external" stands beside the name, 4 after it.
    @Test func `the line ends 12 in and external follows the name`() throws {
        let rects = rects(DiskDropdownPreviewContent.disk())
        // The sample's second volume is Backup, external, with "1.2 TB free of 2.0 TB".
        let (name, external, line) = try (
            #require(rects["volume.1.name"]), #require(rects["volume.1.external"]), #require(rects["volume.1.line"])
        )
        #expect(abs(line.maxX - 336) <= 0.5, "the line ends 12 in from the right")
        #expect(abs(external.minX - name.maxX - SightSpacing.space1) <= 0.5, "external is 4 after the name")
        #expect(external.maxX <= line.minX - SightSpacing.space3 + 0.5, "12 between external and the line")
        #expect(rects["volume.0.external"] == nil, "the startup volume is inside the Mac")
        #expect(abs(name.minX - 12) <= 0.5, "the name starts 12 in")
    }

    /// Under the chart, the span's start, the legend's room and "now" are 12 apart, the legend centered in its room,
    /// and its two keys 12 apart.
    @Test func `the legend's keys and the time axis are 12 apart`() throws {
        let rects = rects(DiskDropdownPreviewContent.disk())
        let start = try #require(rects["chart.start"])
        let legend = try #require(rects["chart.legend"])
        let legendRoom = try #require(rects["chart.legendRoom"])
        let now = try #require(rects["chart.now"])
        let gap = SightSpacing.space3
        #expect(abs(legendRoom.minX - start.maxX - gap) <= 0.5, "the legend's room starts after the start")
        #expect(abs(now.minX - legendRoom.maxX - gap) <= 0.5, "now starts after the legend's room")
        let room = (left: legend.minX - start.maxX, right: now.minX - legend.maxX)
        #expect(abs(room.left - room.right) <= 0.5, "the legend is centered between the start and now: \(room)")
        let (read, write) = try (#require(rects["chart.key.0"]), #require(rects["chart.key.1"]))
        #expect(abs(write.minX - read.maxX - gap) <= 0.5, "the keys are 12 apart")
    }

    /// The widest figure a volume has, "2.0 TB", fits with its name; so does the widest rate pair a row can hold.
    @Test func `the widest sizes fit and nothing overlaps`() throws {
        let long = String(repeating: "Backup of everything ", count: 12)
        let volumes = [
            Fixture.volume("Macintosh HD", instance: "1", startup: true),
            Fixture.volume(long, instance: "2", isInternal: false, free: 1.2e12, total: .known(2_000_000_000_000)),
            Fixture.volume(long, instance: "3", isInternal: false, free: 999e12, total: .known(999_900_000_000_000)),
            Fixture.volume("Short", instance: "4", isInternal: false, free: 1.2e12, total: .known(2_000_000_000_000)),
        ]
        let rects = rects(DiskDropdownView(Fixture.dropdown(volumes)))
        for index in volumes.indices {
            let line = try #require(rects["volume.\(index).line"], "line \(index)")
            let name = try #require(rects["volume.\(index).name"], "name \(index)")
            #expect(line.maxX <= 336.5, "the line \(index) is not cut: it ends at \(line.maxX)")
            #expect(line.width >= 100, "the line \(index) has its whole width: \(line.width)")
            let end = rects["volume.\(index).external"]?.maxX ?? name.maxX
            #expect(end <= line.minX - SightSpacing.space3 + 0.5, "the name \(index) does not reach the line")
        }
        // "2.0 TB" is in the line of the second volume as it is written.
        let spoken = DiskDropdownSpoken.volume(
            volumes[1],
            window: Fixture.window,
            formatter: VitalsFixture.formatter
        )
        #expect(spoken.value == "external, 1.2 terabytes free of 2.0 terabytes")
    }

    /// A state without a value keeps its place in the list: a row of 34 and no bar; a volume with a bar is 48. Nothing
    /// that is not known is drawn as a bar.
    @Test func `the states take the rows they have and none has a bar`() {
        let rects = rects(DiskDropdownPreviewContent.diskStates())
        expectRect(rects, "header.value", height: 26, tolerance: 1)
        expectRect(rects, "chart", top: 57, height: 126)
        var top: CGFloat = 184
        for index in 0 ..< 5 {
            expectRect(rects, "volume.\(index)", left: 0, top: top, width: 348, height: 34, tolerance: 1.5)
            #expect(rects["volume.\(index).bar"] == nil, "volume \(index) has no known space, so no bar")
            top += 35
        }
        #expect(rects["volume.5"] == nil)
        // Five rows of 34 and four lines, then the rates.
        expectRect(rects, "rates", top: 184 + 5 * 34 + 4, height: 28, tolerance: 2)
    }

    /// What stands in a value's place is its own state, laid out as that state: a volume not read yet and a write rate
    /// not read yet are blocks of 36 by 10 (`GlanceLayout.placeholderBlock`), not text; the read rate in a gap is the
    /// words "No reading"; and a volume whose size is not reported is a line of text, "80 GB free". Nothing is written
    /// as "0 bytes free of 0 bytes".
    @Test func `each state is laid out as itself`() throws {
        let rects = rects(DiskDropdownPreviewContent.diskStates())
        let block = GlanceLayout.placeholderBlock
        for name in ["volume.2.line", "rate.1.value"] {
            let rect = try #require(rects[name], "\(name) was not laid out")
            #expect(abs(rect.width - block.width) <= 0.5 && abs(rect.height - block.height) <= 0.5, "\(name): \(rect)")
        }
        let noReading = try #require(rects["rate.0.value"])
        #expect(noReading.width > block.width + 10, "the words, not a block: \(noReading.width)")
        let free = try #require(rects["volume.4.line"])
        #expect(free.width > 50 && free.width < 100, "\"80 GB free\" is shorter than a whole line: \(free.width)")
        #expect(rects["volume.4.bar"] == nil, "no size, no whole, no bar")
    }

    /// The two rates are each their own: in the sample, "6.0 MB/s" is a character wider than "18 MB/s".
    @Test func `the write rate is laid out from the write figure`() throws {
        let rects = rects(DiskDropdownPreviewContent.disk())
        let (read, write) = try (#require(rects["rate.0.value"]), #require(rects["rate.1.value"]))
        #expect(write.width > read.width + 3, "write \(write.width), read \(read.width)")
        #expect(write.minX > read.maxX, "Write's figure stands in the right half")
    }

    /// The volumes before they are read, and where they cannot be, are one row, as the list's own.
    @Test(arguments: [UnknownReason.notReported, .notCovered])
    func `the volumes in a state are one row of 28`(reason: UnknownReason) {
        let rects = rects(DiskDropdownView(Fixture.dropdown(.unknown(reason))))
        expectRect(rects, "volumes", left: 0, top: 184, width: 348, height: 28, tolerance: 1)
        #expect(rects["volume.0"] == nil)
        expectRect(rects, "rates", top: 212, height: 28, tolerance: 1)
    }

    /// With no volumes at all there is no band, and the rates follow the chart's line.
    @Test func `no volumes leave no empty band`() {
        let rects = rects(DiskDropdownView(Fixture.dropdown([])))
        expectRect(rects, "volumes", top: 184, height: 0)
        expectRect(rects, "rates", top: 184, height: 28, tolerance: 1)
    }

    /// Past 640 pt the middle scrolls between the header and the footer, which stay where they are (A4). Twenty volumes
    /// are more than it can hold.
    @Test func `many volumes scroll and the header and footer stay`() {
        let volumes = (0 ..< 20).map { Fixture.volume("Volume \($0)", instance: "\($0)", isInternal: false) }
        let view = DiskDropdownView(Fixture.dropdown(volumes), onBack: {}, onOpenSystem: {})
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 640))
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "header", top: 0, height: 56)
        expectRect(rects, "middle", top: 57, height: 538)
        expectRect(rects, "footer", left: 0, top: 596, width: 348, height: 44)
        expectRect(rects, "footer.openSystem", top: 604, height: 28, right: 340, tolerance: 1)
    }

    /// A short dropdown is as tall as its content: the limit adds nothing, and the footer only adds its own 45.
    @Test func `a short dropdown is its own height, with a footer when given somewhere to go`() {
        let open = DiskDropdownSamples.diskOpen
        #expect(FrameCheck.size(of: DiskDropdownView(DiskDropdownSamples.disk, open: open))
            == CGSize(width: 348, height: 588))
        let withFooter = DiskDropdownView(DiskDropdownSamples.disk, open: open, onBack: {}, onOpenSystem: {})
        #expect(FrameCheck.size(of: withFooter) == CGSize(width: 348, height: 588 + 45))
        // Xcode's three processes are 84 pt, which a closed row does not take.
        #expect(FrameCheck.size(of: DiskDropdownView(DiskDropdownSamples.disk)) == CGSize(width: 348, height: 504))
        let rects = FrameCheck.rects(of: DiskDropdownView(DiskDropdownSamples.disk))
        #expect(rects["header.back"] == nil, "no back button without somewhere to go back to")
        expectRect(rects, "header.title", left: 12, tolerance: 1)
    }
}
