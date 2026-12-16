// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The strip's height cap (views.md §13.12): the strip is as high as it needs, up to what the window leaves above five
/// rows of the table, and never less than what the smallest window leaves with the Offline notice shown; where it needs
/// more, its fields scroll under a sentence that stays whole, and where the sentence alone passes what the cap leaves,
/// the whole of it scrolls. Nothing is cut, and nothing is drawn over a row or over the strip's own fields.
@MainActor
struct ActivityStripCapTests {
    nonisolated static var minimum: CGSize {
        ActivityDetailStripTests.minimum
    }

    /// Five rows with a strip's among them, and the Offline notice above the chips.
    static func fiveRowsOffline(_ strip: ActivityTableRow = ActivityDetailStripTests.longest) -> ActivityTimeline {
        ActivityTimeline(
            lines: [],
            rows: Array(ActivityTableSamples.rows.prefix(ActivityLayout.rowsAboveStrip - 1)) + [strip],
            now: ActivitySamples.now,
            depth: .detail,
            isOffline: true
        )
    }

    static func view(
        _ timeline: ActivityTimeline,
        selection: ActivityLine.Identity,
        size: CGSize = minimum
    ) -> some View {
        ActivityPreviewContent.content(.timeline(timeline), depth: .detail, size: size, selection: selection)
    }

    static func rects(
        _ timeline: ActivityTimeline = fiveRowsOffline(),
        selection: ActivityLine.Identity = ActivityDetailStripTests.longest.id,
        size: CGSize = minimum
    ) -> [String: CGRect] {
        WindowCheck.rects(of: view(timeline, selection: selection, size: size))
    }

    /// The longest strip's row with a hostile name as the left-over agent, as the tool and as the host, in the sentence
    /// and in the fields (the review's renders).
    static func hostile(_ name: String) -> ActivityTableRow {
        let longest = ActivityDetailStripTests.longest
        let detail = longest.detail
        let sentence: [ActivitySamples.Part] = [
            .lead("Held:", .held), .words("a program left over from "), .name(name), .words("'s session ("),
            .name(name), .words(") tried to send data to "), .name(name), .words("."),
        ]
        let who = ActivityTableSamples.cell([.name(name), .words(" · "), .name("acme-api")])
        let tool = ActivityTableSamples.cell([.name(name)])
        let host = ActivityTableSamples.cell([.name(name)], style: .data)
        return ActivityTableRow(
            id: longest.id, actor: longest.actor, time: longest.time, notice: longest.notice, who: longest.who,
            what: longest.what, destination: longest.destination, destinationDetail: longest.destinationDetail,
            sent: longest.sent, received: longest.received, verdict: longest.verdict,
            verdictText: longest.verdictText,
            detail: ActivityDetail(
                sentence: ActivitySamples.line(30, .agent, minutesAgo: 1416, sentence),
                who: who, tool: tool, host: host, firstSeen: detail.firstSeen
            )
        )
    }

    /// Forty Tibetan stacks: a base letter under seven subjoined ones, each a column of marks as tall as seven letters.
    nonisolated static let tibetan = String(
        repeating: "\u{0F40}\u{0F90}\u{0F91}\u{0F92}\u{0F93}\u{0F94}\u{0F95}\u{0F96}", count: 40
    )

    /// Forty of the Arabic ligature U+FDFD: one character, a whole phrase wide.
    nonisolated static let ligatures = String(repeating: "\u{FDFD}", count: 40)

    // MARK: The cap

    @Test func `the cap is the larger of the floor and what the window leaves above five rows`() {
        #expect(ActivityLayout.rowsAboveStrip == 5)
        let window = WindowLayout.detailSize(window: WindowLayout.minimumSize).height
        let chips = ActivityLayout.aboveChips.top + WindowLayout.segmentedHeight + ActivityLayout.aboveChips.bottom
        let notice = SystemLayout.noticeHeight + SightSpacing.space3
        let table = SightSize.sizeRowCompact + 5 * (SightSize.sizeRow + HairlineDivider.width)
        let around = ActivityLayout.aroundStrip.top + ActivityLayout.aroundStrip.bottom
        // The floor is what the smallest window leaves with the notice shown.
        #expect(ActivityLayout.stripFloor == window - chips - notice - table - around)
        let withNotice = window - chips - notice
        let without = window - chips
        #expect(ActivityLayout.stripMaximum(available: withNotice) == ActivityLayout.stripFloor)
        #expect(ActivityLayout.stripMaximum(available: without) == without - table - around)
        #expect(ActivityLayout.stripMaximum(available: without) > ActivityLayout.stripFloor)
        // Never below the floor, and one for one with the room above it.
        #expect(ActivityLayout.stripMaximum(available: 0) == ActivityLayout.stripFloor)
        #expect(ActivityLayout.stripMaximum(available: withNotice - 100) == ActivityLayout.stripFloor)
        for room in [CGFloat(500), 642, 900] {
            let cap = ActivityLayout.stripMaximum(available: room)
            #expect(ActivityLayout.stripMaximum(available: room + 40) == cap + 40)
        }
        let padding = ActivityLayout.stripPadding
        #expect(
            ActivityLayout.stripContentMaximum(available: without)
                == ActivityLayout.stripMaximum(available: without) - padding.top - padding.bottom
        )
        // Room enough for B4's strip: a sentence and two rows of fields.
        #expect(ActivityLayout.stripFloor > 12 + 20 + 10 + 32 + 8 + 32 + 12)
    }

    /// The longest ordinary strip, at the smallest window with the Offline notice, where the window holds five rows and
    /// no more: the strip is held to the floor, scrolls its fields, and leaves the five rows above it.
    @Test func `the longest strip leaves five rows above it at the smallest window, with the notice`() throws {
        let rects = Self.rects()
        let content = try #require(rects["content"])
        let strip = try #require(rects["strip"])
        #expect(rects["offline"] != nil, "the Offline notice is drawn")
        #expect(strip.height <= ActivityLayout.stripFloor + 0.5, "the strip is at most the floor: \(strip.height)")
        #expect(strip.maxY <= content.maxY - WindowLayout.contentInsets.bottom + 0.5, "inside the window")
        for place in 0 ..< ActivityLayout.rowsAboveStrip {
            let row = try #require(rects["row.\(place).line"].flatMap { _ in rects["row.\(place)"] }, "row \(place)")
            #expect(row.maxY <= strip.minY - SightSpacing.space3 + 0.5, "row \(place) is above the strip")
        }
        let card = try #require(rects["card"])
        expectRect(rects, "strip", top: card.maxY + 12)
    }

    /// Past the cap, with a sentence that fits, the sentence stays whole and the fields scroll under it.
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
        let who = try #require(rects["strip.field.who"])
        #expect(who.minY >= scroll.minY - 0.5 && who.minY <= scroll.maxY)
    }

    // MARK: The room the window has

    /// The cap grows with the window: the longest ordinary strip, where the window has room above five rows, is shown
    /// whole, with every value on its lines and nothing cut at its bottom.
    @Test func `with room to spare the longest strip is shown whole`() throws {
        let tall = CGSize(width: Self.minimum.width, height: 1000)
        let rects = Self.rects(size: tall)
        let strip = try #require(rects["strip"])
        #expect(rects["strip.scroll"] == nil, "nothing scrolls")
        #expect(strip.height > ActivityLayout.stripFloor, "it is taller than the floor: \(strip.height)")
        let fields = try #require(rects["strip.fields"])
        #expect(abs(strip.maxY - (fields.maxY + ActivityLayout.stripPadding.bottom)) <= 0.5, "no field is cut")
        let verdict = try #require(rects["strip.value.verdict"])
        #expect(verdict.height >= 35.5, "the verdict's two lines are whole: \(verdict.height)")
        #expect(verdict.maxY <= strip.maxY - ActivityLayout.stripPadding.bottom + 0.5)
    }

    /// Between the two: the cap is what the window leaves above five rows, so a strip is cut only when the window
    /// cannot hold it with five rows. At the smallest window without the notice it is 237 and the longest strip fits.
    @Test func `the longest strip fits where the smallest window has no notice`() throws {
        let timeline = ActivityTimeline(
            lines: [],
            rows: Array(ActivityTableSamples.rows.prefix(ActivityLayout.rowsAboveStrip - 1))
                + [ActivityDetailStripTests.longest],
            now: ActivitySamples.now,
            depth: .detail
        )
        let rects = Self.rects(timeline)
        let strip = try #require(rects["strip"])
        let content = try #require(rects["content"])
        #expect(rects["offline"] == nil)
        #expect(rects["strip.scroll"] == nil, "nothing scrolls: the strip needs \(strip.height)")
        #expect(strip.height <= ActivityLayout.stripMaximum(available: content.height - 66) + 0.5)
        for place in 0 ..< ActivityLayout.rowsAboveStrip {
            let row = try #require(rects["row.\(place)"])
            #expect(row.maxY <= strip.minY - SightSpacing.space3 + 0.5, "row \(place) is above the strip")
        }
    }

    /// The first window holds the longest strip whole.
    @Test func `at the first window the longest strip is shown whole`() throws {
        let rects = Self.rects(size: ActivityPreviewContent.first)
        #expect(rects["strip.scroll"] == nil)
        let strip = try #require(rects["strip"])
        let fields = try #require(rects["strip.fields"])
        #expect(abs(strip.maxY - (fields.maxY + ActivityLayout.stripPadding.bottom)) <= 0.5)
    }

    /// A strip that fits is no taller than it needs, and does not scroll.
    @Test func `a strip that fits is as high as it needs and does not scroll`() throws {
        let rects = Self.rects(ActivityDetailStripTests.fewer, selection: ActivityTableSamples.selected)
        let strip = try #require(rects["strip"])
        let fields = try #require(rects["strip.fields"])
        #expect(rects["strip.scroll"] == nil)
        expectRect(rects, "strip", height: fields.maxY + 12 - strip.minY)
        #expect(strip.height < ActivityLayout.stripFloor)
    }

    /// An event's strip and another account's are well under the cap, so neither scrolls.
    @Test func `the strips of events and of another account's connection do not scroll`() throws {
        for id in [ActivityEventRowTests.start, ActivityEventRowTests.read, ActivityEventRowTests.other] {
            let rects = Self.rects(ActivityEventRowViewTests.few, selection: ActivityLine.Identity(id))
            let strip = try #require(rects["strip"], "\(id)")
            #expect(rects["strip.scroll"] == nil && strip.height < ActivityLayout.stripFloor, "\(id)")
        }
    }

    // MARK: A sentence that is taller than the cap

    /// A name of 40 Tibetan stacks or of 40 ligatures makes a sentence as tall as the cap and more. The sentence never
    /// overlaps anything: once it alone passes what the cap leaves, the whole strip scrolls, sentence and fields
    /// together, in a frame that holds what is drawn. At the smallest window with the notice, five rows stay above the
    /// strip, nothing is drawn below it or over a row, and the fields are under the sentence, never over it.
    @Test(arguments: [tibetan, ligatures], [ColorScheme.light, .dark])
    func `a sentence taller than the cap scrolls with its fields and overlaps nothing`(
        name: String, scheme: ColorScheme
    ) throws {
        let hostile = Self.hostile(name)
        let timeline = Self.fiveRowsOffline(hostile)
        let view = Self.view(timeline, selection: hostile.id)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let strip = try #require(rects["strip"])
        let content = try #require(rects["content"])
        let sentence = try #require(rects["strip.sentence"])
        let leaves = ActivityLayout.stripContentMaximum(available: 434) - ActivityLayout.stripFieldRow
        #expect(sentence.height > leaves, "the sentence alone passes what the cap leaves: \(sentence.height)")
        #expect(strip.height <= ActivityLayout.stripFloor + 0.5, "the strip is at most the floor: \(strip.height)")
        #expect(strip.maxY <= content.maxY - WindowLayout.contentInsets.bottom + 0.5, "inside the window")
        #expect(rects["strip.scroll"] != nil, "the whole of it scrolls")
        for place in 0 ..< ActivityLayout.rowsAboveStrip {
            let row = try #require(rects["row.\(place)"], "row \(place)")
            #expect(row.maxY <= strip.minY - SightSpacing.space3 + 0.5, "row \(place) stays above the strip")
        }
        // The fields are laid out under the sentence, as they are in a strip that does not scroll.
        let fields = try #require(rects["strip.fields"])
        #expect(fields.minY >= sentence.maxY + ActivityLayout.stripGap - 0.5, "the fields are under the sentence")
        // Nothing is drawn outside the strip's frame: the rows above are the rows of the same table with an ordinary
        // sentence, and below the strip there is only the window.
        let ordinary = Self.fiveRowsOffline()
        let plain = Self.view(ordinary, selection: ActivityDetailStripTests.longest.id)
        let reference = try WindowCheck.pixels(of: plain, scheme: scheme)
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
}
