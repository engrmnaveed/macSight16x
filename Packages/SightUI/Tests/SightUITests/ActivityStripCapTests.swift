// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The strip's height cap (views.md §13.12): at the smallest window the table keeps at least five rows above the strip,
/// whatever the strip holds, with the Offline notice shown too. A strip that needs less is no taller than it needs; one
/// that needs more keeps its sentence and scrolls its fields inside the cap, so no word is cut.
@MainActor
struct ActivityStripCapTests {
    nonisolated static var minimum: CGSize {
        ActivityDetailStripTests.minimum
    }

    /// Five rows with the longest strip's among them, and the Offline notice above the chips.
    static var fiveRowsOffline: ActivityTimeline {
        ActivityTimeline(
            lines: [],
            rows: Array(ActivityTableSamples.rows.prefix(ActivityLayout.rowsAboveStrip - 1))
                + [ActivityDetailStripTests.longest],
            now: ActivitySamples.now,
            depth: .detail,
            isOffline: true
        )
    }

    static func rects(
        _ timeline: ActivityTimeline = fiveRowsOffline,
        selection: ActivityLine.Identity = ActivityDetailStripTests.longest.id,
        size: CGSize = minimum
    ) -> [String: CGRect] {
        WindowCheck.rects(of: ActivityPreviewContent.content(
            .timeline(timeline), depth: .detail, size: size, selection: selection
        ))
    }

    // MARK: The cap

    @Test func `the cap is what the smallest window leaves under five rows, the chips and the notice`() {
        #expect(ActivityLayout.rowsAboveStrip == 5)
        let window = WindowLayout.detailSize(window: WindowLayout.minimumSize).height
        let chips = ActivityLayout.aboveChips.top + WindowLayout.segmentedHeight + ActivityLayout.aboveChips.bottom
        let notice = SystemLayout.noticeHeight + SightSpacing.space3
        let rows = SightSize.sizeRowCompact + 5 * (SightSize.sizeRow + HairlineDivider.width)
        let around = ActivityLayout.aroundStrip.top + ActivityLayout.aroundStrip.bottom
        #expect(ActivityLayout.stripMaximum == window - chips - notice - rows - around)
        let padding = ActivityLayout.stripPadding
        #expect(ActivityLayout.stripContentMaximum == ActivityLayout.stripMaximum - padding.top - padding.bottom)
        // Room enough for B4's strip: a sentence and two rows of fields.
        #expect(ActivityLayout.stripMaximum > 12 + 20 + 10 + 32 + 8 + 32 + 12)
    }

    /// The longest strip the review found, at the smallest window with the Offline notice: five rows above it, and it
    /// ends inside the window above the content's inset.
    @Test func `the longest strip leaves five rows above it at the smallest window, with the notice`() throws {
        let rects = Self.rects()
        let content = try #require(rects["content"])
        let strip = try #require(rects["strip"])
        #expect(rects["offline"] != nil, "the Offline notice is drawn")
        #expect(strip.height <= ActivityLayout.stripMaximum + 0.5, "the strip is at most its cap: \(strip.height)")
        #expect(strip.maxY <= content.maxY - WindowLayout.contentInsets.bottom + 0.5, "inside the window")
        for place in 0 ..< ActivityLayout.rowsAboveStrip {
            let row = try #require(rects["row.\(place).line"].flatMap { _ in rects["row.\(place)"] }, "row \(place)")
            #expect(row.maxY <= strip.minY - SightSpacing.space3 + 0.5, "row \(place) is above the strip")
        }
        let card = try #require(rects["card"])
        expectRect(rects, "strip", top: card.maxY + 12)
    }

    /// Past the cap the sentence stays whole and the fields scroll inside the strip: nothing is cut or hidden from the
    /// strip's own accessibility tree.
    @Test func `past the cap the fields scroll under the whole sentence`() throws {
        let rects = Self.rects()
        let strip = try #require(rects["strip"])
        let scroll = try #require(rects["strip.scroll"], "the fields scroll")
        let sentence = try #require(rects["strip.sentence"])
        #expect(sentence.height >= 35.5, "the sentence wraps and is whole: \(sentence.height)")
        #expect(sentence.maxY <= scroll.minY, "the sentence stays above the fields")
        #expect(scroll.maxY <= strip.maxY - ActivityLayout.stripPadding.bottom + 0.5)
        #expect(scroll.minX >= strip.minX && scroll.maxX <= strip.maxX)
        // Every field is in the strip, though the scroll shows some of them: Who, Tool, Host, First seen, ... Verdict.
        let kinds = ActivityStripField.fields(ActivityDetailStripTests.longest).map(\.kind)
        #expect(kinds == [.who, .tool, .host, .firstSeen, .sent, .received, .verdict])
        for kind in kinds {
            #expect(rects["strip.field.\(kind)"] != nil, "\(kind) is in the strip")
        }
        // The first row of fields is what the scroll shows from its top.
        let who = try #require(rects["strip.field.who"])
        #expect(who.minY >= scroll.minY - 0.5 && who.minY <= scroll.maxY)
    }

    /// The cap is the strip's own, not the room left: with the room to spare (a tall window as narrow as the smallest,
    /// whose columns make the strip longest) the longest strip is still at most the cap, and scrolls its fields. This
    /// is the test that fails without the cap, which the room left alone would not catch.
    @Test func `with room to spare the longest strip is still held to the cap`() throws {
        let tall = CGSize(width: Self.minimum.width, height: 1000)
        let rects = Self.rects(size: tall)
        let strip = try #require(rects["strip"])
        #expect(strip.height <= ActivityLayout.stripMaximum + 0.5, "the strip is at most its cap: \(strip.height)")
        #expect(rects["strip.scroll"] != nil, "the fields scroll")
        let content = try #require(rects["content"])
        #expect(strip.maxY < content.maxY - 100, "there was room for a taller strip")
    }

    /// A strip that fits is no taller than it needs, and does not scroll.
    @Test func `a strip that fits is as high as it needs and does not scroll`() throws {
        let timeline = ActivityDetailStripTests.fewer
        let rects = Self.rects(timeline, selection: ActivityTableSamples.selected)
        let strip = try #require(rects["strip"])
        let fields = try #require(rects["strip.fields"])
        #expect(rects["strip.scroll"] == nil)
        expectRect(rects, "strip", height: fields.maxY + 12 - strip.minY)
        #expect(strip.height < ActivityLayout.stripMaximum)
    }

    /// The same strip at the first window, where the cap leaves it room it does not need.
    @Test func `at the first window the longest strip is the cap or less`() throws {
        let rects = Self.rects(size: ActivityPreviewContent.first)
        let strip = try #require(rects["strip"])
        #expect(strip.height <= ActivityLayout.stripMaximum + 0.5)
    }

    /// An event's strip and another account's are well under the cap, so neither scrolls.
    @Test func `the strips of events and of another account's connection do not scroll`() throws {
        for id in [ActivityEventRowTests.start, ActivityEventRowTests.read, ActivityEventRowTests.other] {
            let rects = WindowCheck.rects(of: ActivityPreviewContent.content(
                .timeline(ActivityEventRowViewTests.few), depth: .detail, size: Self.minimum,
                selection: ActivityLine.Identity(id)
            ))
            let strip = try #require(rects["strip"], "\(id)")
            #expect(rects["strip.scroll"] == nil && strip.height < ActivityLayout.stripMaximum, "\(id)")
        }
    }
}
