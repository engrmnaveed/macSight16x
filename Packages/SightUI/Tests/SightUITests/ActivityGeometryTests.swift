// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The timeline's geometry against B3 (views.md §5.1, §13.5), drawn whole with no height limit, since a region that
/// scrolls draws nothing into an image. The numbers are B3's: `.view`'s insets (20 above, 24 at the sides), `.card`,
/// `.ln` (at least 36 high, 16 before and after, 12 between the parts, a 1 px `line` above every line but the first),
/// `.app.s20` (20) and the 72 px time column.
@MainActor
struct ActivityGeometryTests {
    /// The sample timeline in the first window's content area.
    private func rects() -> [String: CGRect] {
        rects(ActivityPreviewContent.content(.timeline(ActivitySamples.timeline)))
    }

    private func rects(_ view: some View) -> [String: CGRect] {
        WindowCheck.rects(of: view)
    }

    @Test func `the card sits inside the content's insets, as wide as the content`() {
        let rects = rects()
        expectRect(rects, "content", left: 0, top: 0, width: 972, height: 708)
        expectRect(rects, "card", left: 24, top: 20, width: 924)
    }

    @Test func `a line is 36 high with its mark, sentence and time in place`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        for place in 0 ..< 3 {
            let row = try #require(rects["row.\(place)"], "row \(place)")
            #expect(row.minX == card.minX && row.width == card.width, "row \(place) spans the card")
            expectRect(rects, "row.\(place)", height: 36)
            expectRect(
                rects, "row.\(place).mark", left: row.minX + 16, top: row.minY + 8, width: 20, height: 20
            )
            let sentence = try #require(rects["row.\(place).sentence"])
            #expect(abs(sentence.minX - (row.minX + 16 + 20 + 12)) <= 0.5, "the sentence starts 12 after the mark")
            #expect(abs(sentence.midY - row.midY) <= 0.5, "the sentence is centred on the line")
            let time = try #require(rects["row.\(place).time"])
            #expect(abs(time.maxX - (row.maxX - 16)) <= 0.5, "the time ends 16 before the line's end")
            #expect(time.minX >= row.maxX - 16 - 72 - 0.5, "the time stays in its 72 pt column")
            expectRect(rects, "row.\(place).timeColumn", width: 72, right: row.maxX - 16)
            let column = try #require(rects["row.\(place).timeColumn"])
            expectRect(rects, "row.\(place).sentenceColumn", left: row.minX + 48, right: column.minX - 12)
        }
    }

    /// The first line meets the card's top; each later one sits under a 1 pt hairline.
    @Test func `a hairline separates two lines, and none is above the first`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        expectRect(rects, "row.0", top: card.minY)
        #expect(rects["row.0.line"] == nil)
        let first = try #require(rects["row.0"])
        expectRect(rects, "row.1.line", left: card.minX, top: first.maxY, width: card.width, height: 1)
        expectRect(rects, "row.1", top: first.maxY + 1)
    }

    /// The card holds every line: nine lines and eight hairlines, as tall as they are.
    @Test func `the card is as tall as its lines`() {
        let rects = WindowCheck.rects(of: ActivityPreviewContent.whole())
        let count = ActivitySamples.lines.count
        expectRect(rects, "card", height: CGFloat(count) * 36 + CGFloat(count - 1))
        expectRect(rects, "row.\(count - 1)", height: 36)
    }

    /// A sentence longer than the room is cut at its end on one line, so the line keeps its height (B3: `.trunc`).
    @Test func `a long sentence stays on one line`() throws {
        let long = ActivitySamples.line(1, .other, minutesAgo: 3, [
            .name(String(repeating: "Zed ", count: 10)), .words(String(repeating: " talked to GitHub", count: 20)),
        ])
        let timeline = ActivityTimeline(lines: [long], now: ActivitySamples.now, depth: .glance)
        let rects = rects(ActivityPreviewContent.content(.timeline(timeline)))
        expectRect(rects, "row.0", height: 36)
        let sentence = try #require(rects["row.0.sentence"])
        #expect(sentence.height <= 18.5)
    }

    @Test func `the Unavailable banner sits at the top of the content`() {
        let rects = rects(ActivityPreviewContent.content(.unavailable))
        expectRect(rects, "banner", left: 24, top: 20, width: 924, height: 36)
    }

    /// Before the feed's first page, at 4× and 16× (later pieces), with lines worded at another depth than the one
    /// shown, and with no line, the section draws nothing.
    @Test func `the section draws the timeline only at 1× with lines worded at 1×`() {
        let detail = ActivityTimeline(lines: ActivitySamples.lines, now: ActivitySamples.now, depth: .detail)
        let empty = ActivityTimeline(lines: [], now: ActivitySamples.now, depth: .glance)
        let cases: [(ActivityPage?, Depth)] = [
            (nil, .glance), (.timeline(ActivitySamples.timeline), .detail),
            (.timeline(ActivitySamples.timeline), .inspect),
            (.timeline(detail), .glance), (.timeline(empty), .glance),
        ]
        for (page, depth) in cases {
            let rects = rects(ActivityPreviewContent.content(page, depth: depth))
            #expect(rects["card"] == nil && rects["banner"] == nil, "\(depth)")
        }
        #expect(rects()["card"] != nil)
    }
}
