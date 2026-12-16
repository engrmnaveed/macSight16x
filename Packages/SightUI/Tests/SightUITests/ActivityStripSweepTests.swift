// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// A sentence taller than the strip's cap at every height of the window (views.md §13.12), not only at the smallest
/// one: a name of forty Tibetan stacks, of forty ligatures and a milder one, 960 wide, from 600 to 900 tall in steps of
/// 25 and at 678, with the Offline notice and without. At each, nothing is drawn over a row or over the strip's own
/// fields, the strip is no taller than its cap, and five rows stay above it; at two of the heights, in light and dark,
/// the pixels above and below the strip are the window's own.
@MainActor
struct ActivityStripSweepTests {
    /// Forty stacks of five scalars: a sentence a little taller than the room the fields leave, as the review found at
    /// 960 × 600 without the notice.
    nonisolated static let milder = String(repeating: "\u{0F40}\u{0F90}\u{0F91}\u{0F92}\u{0F93}", count: 40)

    nonisolated static let names = [ActivityStripCapTests.tibetan, ActivityStripCapTests.ligatures, milder]

    /// The window's heights: from the smallest to 900 in steps of 25, and 678, where the review found the worst.
    nonisolated static let heights: [CGFloat] = Array(stride(from: CGFloat(600), through: 900, by: 25)) + [678]

    /// The content area of a window 960 wide and `height` tall.
    nonisolated static func area(window height: CGFloat) -> CGSize {
        WindowLayout.detailSize(window: CGSize(width: WindowLayout.minimumSize.width, height: height))
    }

    /// The height the table view is given in an area, under the chips and the Offline notice when it is shown.
    static func room(_ area: CGSize, isOffline: Bool) -> CGFloat {
        let chips = ActivityLayout.aboveChips.top + WindowLayout.segmentedHeight + ActivityLayout.aboveChips.bottom
        let notice = isOffline ? SystemLayout.noticeHeight + SightSpacing.space3 : 0
        return area.height - chips - notice
    }

    /// Five rows, the last the strip's, with the Offline notice or without.
    static func fiveRows(_ strip: ActivityTableRow, isOffline: Bool) -> ActivityTimeline {
        ActivityTimeline(
            lines: [],
            rows: Array(ActivityTableSamples.rows.prefix(ActivityLayout.rowsAboveStrip - 1)) + [strip],
            now: ActivitySamples.now,
            depth: .detail,
            isOffline: isOffline
        )
    }

    /// The table with `strip`'s row selected, in an area.
    static func view(_ strip: ActivityTableRow, isOffline: Bool, area: CGSize) -> some View {
        ActivityStripCapTests.view(fiveRows(strip, isOffline: isOffline), selection: strip.id, size: area)
    }

    /// What is wrong with an arrangement, in words, for the room the table view had; nothing when it is right.
    static func wrong(_ rects: [String: CGRect], room: CGFloat) -> [String] {
        guard let strip = rects["strip"], let content = rects["content"], let sentence = rects["strip.sentence"],
              let fields = rects["strip.fields"], let mark = rects["strip.mark"]
        else { return ["the strip is not drawn"] }
        let padding = ActivityLayout.stripPadding
        var wrong: [String] = []
        if strip.height > ActivityLayout.stripMaximum(available: room) + 0.5 {
            wrong.append("the strip is \(strip.height) high, past its cap")
        }
        if strip.maxY > content.maxY - WindowLayout.contentInsets.bottom + 0.5 {
            wrong.append("the strip leaves the window")
        }
        for place in 0 ..< ActivityLayout.rowsAboveStrip {
            guard let row = rects["row.\(place)"] else {
                wrong.append("row \(place) is not drawn")
                continue
            }
            if row.maxY > strip.minY - SightSpacing.space3 + 0.5 {
                wrong.append("row \(place) is under the strip")
            }
        }
        let inside = strip.minY + padding.top
        if sentence.minY < inside - 0.5 {
            wrong.append("the sentence starts \(inside - sentence.minY) above the strip's inside")
        }
        if mark.minY < inside - 0.5 {
            wrong.append("the mark starts above the strip's inside")
        }
        // The fields are under the sentence, a gap below its last line: where only they scroll, their scroll view
        // starts there; where all of it scrolls, they follow the sentence inside it.
        let over = sentence.maxY + ActivityLayout.stripGap - fields.minY
        if over > 0.5 {
            wrong.append("the sentence's last line is \(over) over the fields")
        }
        if let scroll = rects["strip.scroll"], scroll.maxY > strip.maxY - padding.bottom + 0.5 {
            wrong.append("the scroll view is drawn past the strip")
        }
        return wrong
    }

    /// Draws the table with `strip`'s row selected at every height of the window, with the Offline notice and without,
    /// and holds that nothing is wrong with any of them.
    static func expectSweepIsRight(_ strip: ActivityTableRow) {
        for isOffline in [true, false] {
            for height in heights {
                let area = Self.area(window: height)
                let rects = WindowCheck.rects(of: view(strip, isOffline: isOffline, area: area))
                let wrong = Self.wrong(rects, room: room(area, isOffline: isOffline))
                #expect(wrong.isEmpty, "a window 960 × \(height), notice \(isOffline): \(wrong)")
            }
        }
    }

    /// Draws a table whose selected row has a hostile sentence and the same table with an ordinary one, in one window,
    /// and holds that the pixels above the strip are the same and those below it are the window's alone.
    static func expectNothingDrawnOutside(
        _ hostile: ActivityTableRow, isOffline: Bool, area: CGSize, scheme: ColorScheme
    ) throws {
        let view = Self.view(hostile, isOffline: isOffline, area: area)
        let ordinary = Self.view(ActivityDetailStripTests.longest, isOffline: isOffline, area: area)
        let strip = try #require(WindowCheck.rects(of: view, scheme: scheme)["strip"])
        let reference = try WindowCheck.pixels(of: ordinary, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let top = Int(strip.minY * 2) - 2
        #expect(top > 0 && pixels.width == reference.width)
        var changed = 0
        for row in 0 ..< top {
            for column in stride(from: 0, to: pixels.width, by: 3) where pixels[column, row] != reference[column, row] {
                changed += 1
            }
        }
        #expect(changed == 0, "\(changed) pixels above the strip differ from the same table with an ordinary sentence")
        let below = Int(strip.maxY * 2) + 3
        let background = pixels[4, pixels.height - 2]
        var stray = 0
        for row in below ..< pixels.height {
            for column in stride(from: 0, to: pixels.width, by: 3) where pixels[column, row] != background {
                stray += 1
            }
        }
        #expect(stray == 0, "\(stray) pixels below the strip are not the window's")
    }

    // MARK: The sweep

    @Test(arguments: names)
    func `a tall sentence overlaps nothing at any height of the window, with the notice and without`(
        name: String
    ) {
        Self.expectSweepIsRight(ActivityStripCapTests.hostile(name))
    }

    /// A strip that does not scroll has the room it needs, and one that does scroll its fields keeps its whole
    /// sentence: the sweep's rules hold for the ordinary strips too.
    @Test func `the longest ordinary strip overlaps nothing at any height of the window`() {
        Self.expectSweepIsRight(ActivityDetailStripTests.longest)
    }

    /// Where the review found the worst (960 × 678 without the notice) and in the band with it (800, with), in both
    /// colour schemes: nothing is drawn above the strip but the table, nor below it but the window.
    @Test(arguments: names, [ColorScheme.light, .dark])
    func `nothing is drawn outside the strip's frame, in light and dark`(name: String, scheme: ColorScheme) throws {
        let row = ActivityStripCapTests.hostile(name)
        try Self.expectNothingDrawnOutside(row, isOffline: false, area: Self.area(window: 678), scheme: scheme)
        try Self.expectNothingDrawnOutside(row, isOffline: true, area: Self.area(window: 800), scheme: scheme)
    }
}
