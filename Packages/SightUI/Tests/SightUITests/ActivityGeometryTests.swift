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

    @Test func `the chips sit inside the content's insets, and the card 12 under them`() throws {
        let rects = rects()
        expectRect(rects, "content", left: 0, top: 0, width: 972, height: 708)
        expectRect(rects, "chips", left: 24, top: 20, height: 34)
        let chips = try #require(rects["chips"])
        expectRect(rects, "card", left: 24, top: chips.maxY + 12, width: 924)
        for segment in 0 ..< 3 {
            #expect(rects["chips.segment.\(segment)"] != nil, "segment \(segment)")
        }
        #expect(rects["chips.segment.3"] == nil, "no Agents chip")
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
            let start = rects["row.\(place).lead"] ?? sentence
            #expect(abs(start.minX - (row.minX + 16 + 20 + 12)) <= 0.5, "the sentence starts 12 after the mark")
            #expect(abs(sentence.midY - row.midY) <= 0.5, "the sentence is centred on the line")
            let time = try #require(rects["row.\(place).time"])
            #expect(abs(time.maxX - (row.maxX - 16)) <= 0.5, "the time ends 16 before the line's end")
            #expect(time.minX >= row.maxX - 16 - Self.timeWidth - 0.5, "the time stays in its column")
            expectRect(rects, "row.\(place).timeColumn", width: Self.timeWidth, right: row.maxX - 16)
            let column = try #require(rects["row.\(place).timeColumn"])
            expectRect(rects, "row.\(place).sentenceColumn", left: row.minX + 48, right: column.minX - 12)
        }
    }

    /// The time column, wider than B3's 72 so that the widest time the formatter gives fits whole: "59 seconds ago"
    /// (P2's review, finding 4), every minute ago, and every clock time of a day in US English.
    static let timeWidth: CGFloat = 88

    @Test func `the time column fits the widest time`() throws {
        let formatter = FixedRendering.formatter
        let now = ActivitySamples.now
        let start = formatter.calendar.startOfDay(for: now)
        let times = (1 ..< 60).map { formatter.timestamp(now.addingTimeInterval(-Double($0)), now: now) }
            + (1 ..< 60).map { formatter.timestamp(now.addingTimeInterval(-Double($0) * 60), now: now) }
            + stride(from: 0, to: 86400, by: 60).map { formatter.clockTime(start.addingTimeInterval(Double($0))) }
        #expect(times.contains("59 seconds ago"))
        #expect(ActivityLayout.timeWidth == Self.timeWidth)
        let rects = WindowCheck.rects(of: VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Set(times)).sorted(), id: \.self) { time in
                Text(verbatim: time).sightType(.caption).fixedSize().frameProbe("time.\(time)")
            }
        })
        let widest = try #require(rects.filter { $0.key.hasPrefix("time.") }.max { $0.value.width < $1.value.width })
        #expect(widest.value.width <= ActivityLayout.timeWidth, "\(widest.key) is \(widest.value.width) wide")
        #expect(widest.value.width > ActivityLayout.timeWidth - 12, "the column is no wider than it needs")
    }

    /// Each group starts with its 24 pt header on `surface-2`; a hairline is above every row, and above every header
    /// but the first, so the first header meets the card's top.
    @Test func `headers and hairlines`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        expectRect(rects, "group.0", left: card.minX, top: card.minY, width: card.width, height: 24)
        let header = try #require(rects["group.0"])
        expectRect(rects, "row.0.line", left: card.minX, top: header.maxY, width: card.width, height: 1)
        expectRect(rects, "row.0", top: header.maxY + 1)
        let first = try #require(rects["row.0"])
        expectRect(rects, "row.1.line", top: first.maxY, height: 1)
        expectRect(rects, "row.1", top: first.maxY + 1)
        let second = try #require(rects["row.1"])
        expectRect(rects, "group.1", top: second.maxY + 1, height: 24)
        #expect(rects["group.0.count"] == nil && rects["group.1.count"] == nil, "a day's header shows no count")
    }

    /// The card holds every entry: two headers, a hairline above the second, and ten rows (nine lines and the gap)
    /// each with its hairline.
    @Test func `the card is as tall as its groups and entries`() {
        let rects = WindowCheck.rects(of: ActivityPreviewContent.whole())
        let count = ActivitySamples.lines.count + ActivitySamples.gaps.count
        expectRect(rects, "card", height: 2 * 24 + 1 + CGFloat(count) * 37)
        expectRect(rects, "row.\(count - 1)", height: 36)
    }

    /// A lead's glyph sits before its word, centred on the line, and the sentence follows it.
    @Test func `a lead's glyph comes before the sentence`() throws {
        let rects = rects()
        let row = try #require(rects["row.2"])
        let glyph = try #require(rects["row.2.lead"])
        let sentence = try #require(rects["row.2.sentence"])
        #expect(abs(glyph.minX - (row.minX + 48)) <= 0.5)
        #expect(abs(sentence.minX - (glyph.maxX + 4)) <= 0.5)
        #expect(abs(glyph.midY - row.midY) <= 1)
        #expect(rects["row.0.lead"] == nil)
    }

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

    @Test func `the Unavailable banner sits at the top of the content, with no chips`() {
        let rects = rects(ActivityPreviewContent.content(ActivitySamples.unavailable))
        expectRect(rects, "banner", left: 24, top: 20, width: 924, height: 36)
        #expect(rects["chips"] == nil)
    }

    /// Words too long for one line, as that clearing needs room, wrap: the banner grows and nothing is cut.
    @Test func `the Unavailable banner grows with its words`() throws {
        let words = "Today's connections can't be shown yet. Sight couldn't clear stored data: it needs about 1.2 GB "
            + "of free space. It tries again within the hour. " + String(repeating: "And it says so. ", count: 6)
        let banner = try #require(rects(ActivityPreviewContent.content(.unavailable(words)))["banner"])
        #expect(banner.height > 36 && banner.width == 924)
    }

    /// Offline, the banner sits above the chips, and the timeline stays.
    @Test func `the Offline banner sits above the chips`() throws {
        let timeline = ActivityTimeline(
            lines: ActivitySamples.lines, now: ActivitySamples.now, depth: .glance, isOffline: true
        )
        let rects = rects(ActivityPreviewContent.content(.timeline(timeline)))
        expectRect(rects, "offline", left: 24, top: 20, width: 924, height: 36)
        let banner = try #require(rects["offline"])
        expectRect(rects, "chips", left: 24, top: banner.maxY + 12)
        #expect(rects["card"] != nil)
        #expect(self.rects()["offline"] == nil)
    }

    /// Before the first page, and with lines worded at another depth, six skeleton rows at a line's height under the
    /// chips; with nothing yet, the Empty sentences under them; with a short list of today's, the closing sentence 12
    /// under the card; at 4× the table (`ActivityTableGeometryTests`); at 16×, which Activity does not offer, nothing.
    @Test func `each state draws its parts`() throws {
        let detail = ActivityTimeline(lines: ActivitySamples.lines, now: ActivitySamples.now, depth: .detail)
        for page in [nil, ActivityPage.timeline(detail)] {
            let rects = rects(ActivityPreviewContent.content(page))
            #expect(rects["chips"] != nil)
            for place in 0 ..< 6 {
                expectRect(rects, "skeleton.\(place)", height: 36)
            }
            #expect(rects["row.0"] == nil)
        }
        let empty = rects(ActivityPreviewContent.content(.timeline(
            ActivityTimeline(lines: [], now: ActivitySamples.now, depth: .glance)
        )))
        #expect(empty["chips"] != nil && empty["empty"] != nil && empty["card"] == nil)
        let few = ActivityTimeline(
            lines: Array(ActivitySamples.lines.prefix(2)), now: ActivitySamples.now, depth: .glance
        )
        let short = rects(ActivityPreviewContent.content(.timeline(few)))
        let card = try #require(short["card"])
        expectRect(short, "complete", left: 24, top: card.maxY + 12)
        #expect(rects()["complete"] == nil)
        let inspect = rects(ActivityPreviewContent.content(.timeline(ActivitySamples.timeline), depth: .inspect))
        #expect(inspect["card"] == nil && inspect["chips"] == nil && inspect["banner"] == nil, "16×")
        // At 4× the 1× lines are all there is until the rows come: the skeleton, never 1× lines in a 4× section.
        let lines = rects(ActivityPreviewContent.content(.timeline(ActivitySamples.timeline), depth: .detail))
        #expect(lines["skeleton.0"] != nil && lines["row.0"] == nil && lines["header"] == nil, "4×")
        let table = rects(ActivityPreviewContent.content(.timeline(ActivityTableSamples.timeline), depth: .detail))
        #expect(table["header"] != nil && table["chips"] != nil && table["row.0.who"] != nil, "4×")
        let wrong = rects(ActivityPreviewContent.content(.timeline(ActivityTableSamples.timeline), depth: .glance))
        #expect(wrong["skeleton.0"] != nil && wrong["header"] == nil, "rows are never drawn at 1×")
    }
}
