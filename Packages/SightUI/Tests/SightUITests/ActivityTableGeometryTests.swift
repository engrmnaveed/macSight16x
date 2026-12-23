// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The 4× table's geometry against B4 (views.md §5.1, §13.10), drawn whole with no height limit, since a region that
/// scrolls draws nothing into an image. The numbers are B4's: `.view`'s insets (20 above, 24 at the sides) and its
/// 12 between the chips and the card; `.tr` (12 in from each side, 12 between columns, a 1 px `line` above every row);
/// `.tr.th` (28 high, `surface-2`); `.r4` (the columns, rows at least 36 high, ruling D7); `.app.s20` and `.who`'s 6.
@MainActor
struct ActivityTableGeometryTests {
    /// The places of the rows that are not gaps, in a render of the sample table: every sample row, and the gap's place
    /// left out.
    func rowPlaces(_ rects: [String: CGRect]) -> [Int] {
        let places = (0 ..< 20).filter { rects["row.\($0).who"] != nil }
        #expect(places.count == ActivityTableSamples.rows.count)
        return places
    }

    func rects(
        _ timeline: ActivityTimeline = ActivityTableSamples.timeline,
        size: CGSize = ActivityPreviewContent.first
    ) -> [String: CGRect] {
        WindowCheck.rects(of: ActivityPreviewContent.content(.timeline(timeline), depth: .detail, size: size))
    }

    /// Every size of the table that is not a token, with the frame each cites.
    @Test func `the sizes that are not tokens are the frame's, or say why not`() {
        #expect(ActivityLayout.timeColumn == 76) // B4 .r4's 68, widened for "10:00:00 PM" (below)
        #expect(ActivityLayout.actorColumn == 124) // B4 .r4
        #expect(ActivityLayout.destinationColumn == 200) // B4 .r4
        #expect(ActivityLayout.amountColumn == 84) // B4 .r4's 60 and 68, widened for the cells' words
        #expect(ActivityLayout.verdictColumn == 120) // B4 .r4's 92, widened for "Stopped by you"
        #expect(ActivityLayout.actorGap == 6) // B4 .who
        #expect(ActivityLayout.chipHeight == 20 && ActivityLayout.chipGlyph == 10) // .chip
        #expect(ActivityLayout.sortGlyph == 10) // .g.chev.z10
        #expect(SightSize.sizeRow == 36 && SightSize.sizeRowCompact == 28) // ruling D7; .tr.th
    }

    @Test func `the card sits under the chips, the header 28 high on top`() throws {
        let rects = rects()
        let chips = try #require(rects["chips"])
        expectRect(rects, "card", left: 24, top: chips.maxY + 12, width: 924)
        let card = try #require(rects["card"])
        expectRect(rects, "header", left: card.minX, top: card.minY, width: card.width, height: 28)
        let header = try #require(rects["header"])
        expectRect(rects, "row.0.line", left: card.minX, top: header.maxY, width: card.width, height: 1)
        expectRect(rects, "row.0", left: card.minX, top: header.maxY + 1, width: card.width, height: 36)
    }

    /// The columns in B4's order and places: the Time column 12 in, each next one 12 after the last, What happened
    /// taking the room left, the amounts at the trailing edge of their columns.
    @Test func `the columns line up under their titles`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        let widths = ActivityLayout.tableColumns(width: card.width)
        #expect(widths == [76, 124, 140, 200, 84, 84, 120], "\(widths)")
        var lefts: [CGFloat] = []
        var left = card.minX + 12
        for width in widths {
            lefts.append(left)
            left += width + 12
        }
        #expect(abs(left - 12 - (card.maxX - 12)) <= 0.5, "the last column ends 12 before the card's edge")
        for (column, place) in [("time", 0), ("actor", 1), ("what", 2), ("destination", 3), ("verdict", 6)] {
            let title = try #require(rects["header.\(column)"], "\(column)")
            #expect(abs(title.minX - lefts[place]) <= 0.5, "\(column) starts at \(lefts[place]), not \(title.minX)")
        }
        for (column, place) in [("sent", 4), ("received", 5)] {
            let title = try #require(rects["header.\(column)"])
            #expect(abs(title.maxX - (lefts[place] + widths[place])) <= 0.5, "\(column)'s title at its trailing edge")
        }
        for place in rowPlaces(rects) {
            let row = try #require(rects["row.\(place)"])
            expectRect(rects, "row.\(place).time", left: lefts[0])
            expectRect(rects, "row.\(place).mark", left: lefts[1], top: row.midY - 10, width: 20, height: 20)
            expectRect(rects, "row.\(place).who", left: lefts[1] + 20 + 6)
            expectRect(rects, "row.\(place).what", left: lefts[2])
            expectRect(rects, "row.\(place).destination", left: lefts[3])
            expectRect(rects, "row.\(place).sent", left: lefts[4], width: widths[4])
            expectRect(rects, "row.\(place).received", left: lefts[5], width: widths[5])
            expectRect(rects, "row.\(place).verdict", left: lefts[6])
            let what = try #require(rects["row.\(place).what"])
            #expect(what.width <= widths[2] + 0.5, "the phrase stays in its column")
            #expect(abs(what.midY - row.midY) <= 0.5, "the phrase is centred on the row")
        }
    }

    /// The destination's title over its host: the two lines fit the 36 high row (ruling D7), which B4's spec at 28
    /// could not hold. A destination that is not kept (Safari's, decision 98) has no host, so its title is alone.
    @Test func `the destination's two lines fit a row of 36`() throws {
        let rects = rects()
        var alone = 0
        for place in rowPlaces(rects) {
            let row = try #require(rects["row.\(place)"])
            expectRect(rects, "row.\(place)", height: 36)
            let title = try #require(rects["row.\(place).destination"])
            guard let host = rects["row.\(place).host"] else {
                alone += 1
                #expect(abs(title.midY - row.midY) <= 0.5, "a title with no host is centred on the row")
                continue
            }
            #expect(host.minY >= title.maxY - 0.5, "the host is beneath the title")
            #expect(title.minY >= row.minY && host.maxY <= row.maxY, "both lines inside the row")
            expectRect(rects, "row.\(place).host", height: 14)
        }
        #expect(alone == 1 && ActivityTableSamples.rows.count { $0.destinationDetail == nil } == 1)
    }

    /// The widest words of the amount and verdict cells fit their columns: B4's 60, 68 and 92 fit only its figures and
    /// "In scope" (the reason for the widened columns).
    @Test func `the widest cell words fit their columns`() throws {
        let amounts = ["Not known yet", "Not known", "At least 1.2 MB", "At least 999 KB"]
        // A held upload's, from 1 KB up; under it, `a size wider than its column takes the words' type`.
        let sizes = ["999 bytes", "1.2 MB", "38 MB", "999 KB", "0 of 1.2 MB", "0 of 999 KB", "0 of 999 MB"]
        let chips: [(ActivityTableRow.Verdict, String)] = [
            (.inScope, "In scope"), (.allowed, "Allowed"), (.new, "New"), (.noted, "Noted"), (.held, "Held"),
            (.stopped, "Stopped"), (.stoppedByYou, "Stopped by you"), (.notDecided, "Seen only"),
        ]
        let rects = WindowCheck.rects(of: VStack(alignment: .leading, spacing: 0) {
            ForEach(amounts, id: \.self) { text in
                Text(verbatim: text).sightType(.caption).fixedSize().frameProbe("amount.\(text)")
            }
            ForEach(sizes, id: \.self) { text in
                Text(verbatim: text).sightType(.data).fixedSize().frameProbe("size.\(text)")
            }
            ForEach(chips, id: \.1) { verdict, text in
                ActivityVerdictChip(verdict: verdict, text: text).fixedSize().frameProbe("chip.\(text)")
            }
        })
        for text in amounts {
            let width = try #require(rects["amount.\(text)"]).width
            #expect(width <= ActivityLayout.amountColumn, "\(text) is \(width) wide")
        }
        for text in sizes {
            #expect(try #require(rects["size.\(text)"]).width <= ActivityLayout.amountColumn, "\(text)")
        }
        for (_, text) in chips {
            let width = try #require(rects["chip.\(text)"]).width
            #expect(width <= ActivityLayout.verdictColumn, "\(text) is \(width) wide")
        }
        let widest = try #require(rects["chip.Stopped by you"]).width
        #expect(widest > ActivityLayout.verdictColumn - 16, "the column is no wider than it needs: \(widest)")
        let amount = try #require(rects["amount.At least 1.2 MB"]).width
        #expect(amount > ActivityLayout.amountColumn - 12, "the amount column is no wider than it needs: \(amount)")
    }

    /// A held upload of less than 1 KB is the one size wider than its column in `data`. It is drawn whole in `caption`,
    /// not cut, and every other size stays in `data`.
    @Test(arguments: [
        ("0 of 999 bytes", TypeStyle.caption), ("0 of 10 bytes", .caption), ("0 of 1 byte", .data),
        ("0 of 1.2 MB", .data), ("0 of 999 KB", .data), ("999 bytes", .data),
    ])
    func `a size wider than its column takes the words' type`(text: String, type: TypeStyle) throws {
        func pixels(_ view: some View) throws -> [UInt8] {
            try WindowCheck.pixels(
                of: view.frame(width: ActivityLayout.amountColumn, height: ActivityLayout.chipHeight),
                scheme: .light,
                drawing: .coreGraphics
            ).bytes
        }
        let rects = WindowCheck.rects(of: Text(verbatim: text).sightType(type).fixedSize().frameProbe("whole"))
        let width = try #require(rects["whole"]).width
        #expect(width <= ActivityLayout.amountColumn, "\(text) is \(width) wide")
        let cell = try pixels(ActivityAmountCell(amount: ActivityAmount(kind: .exact, text: text, bytes: 0)))
        let whole = try pixels(
            Text(verbatim: text).sightType(type).monospacedDigit().foregroundStyle(SightColor.ink).fixedSize()
                .frame(maxWidth: .infinity, alignment: .trailing)
        )
        #expect(cell == whole)
    }

    /// A gap is a row across the table: its time in the Time column, its sentence across the rest.
    @Test func `a gap is a row across the table`() throws {
        let rects = rects()
        let card = try #require(rects["card"])
        let place = try #require(
            (0 ..< 20).first { rects["row.\($0).sentence"] != nil },
            "a gap's row"
        )
        let row = try #require(rects["row.\(place)"])
        #expect(row.minX == card.minX && row.width == card.width)
        expectRect(rects, "row.\(place)", height: 36)
        expectRect(rects, "row.\(place).time", left: card.minX + 12)
        let sentence = try #require(rects["row.\(place).sentence"])
        #expect(sentence.minX >= card.minX + 12 + 76 + 12 + 20, "the sentence starts after the time and the mark")
        #expect(rects["row.\(place).day"] == nil, "a gap of today shows no day")
    }

    /// A gap that ended on another day shows its day beneath its time, as a row does (the lead's ruling F5).
    @Test func `a gap of another day shows its day beneath its time`() throws {
        let now = ActivitySamples.now
        let gap = try #require(ObservationGap(
            from: now.addingTimeInterval(-40 * 3600), to: now.addingTimeInterval(-30 * 3600), reason: .fellBehind
        ))
        let line = ActivityGapLine(gap, now: now, formatter: FixedRendering.formatter)
        let timeline = ActivityTimeline(
            lines: [], rows: Array(ActivityTableSamples.rows.prefix(1)), now: now, depth: .detail, gaps: [line]
        )
        let rects = rects(timeline)
        let time = try #require(rects["row.1.time"])
        let day = try #require(rects["row.1.day"], "the gap's day")
        #expect(day.minY >= time.minY + 13.5 && day.minX == time.minX, "beneath the time")
        #expect(line.shownDay(now: now, formatter: FixedRendering.formatter) == "Yesterday")
        let spoken = ActivitySpoken.tableGap(line, now: now, formatter: FixedRendering.formatter)
        #expect(spoken.value == "4:02\u{202F}AM, Yesterday")
    }

    /// The header shows the order: a chevron beside the column sorted by, none beside the others.
    @Test func `the header shows which column it is sorted by`() {
        let rects = rects()
        #expect(rects["header.time.sorted"] != nil)
        for column in ["actor", "destination", "sent", "received", "verdict"] {
            #expect(rects["header.\(column).sorted"] == nil, "\(column)")
        }
        #expect(ActivityTableHeader.symbol(isAscending: false) == "chevron.down")
        #expect(ActivityTableHeader.symbol(isAscending: true) == "chevron.up")
    }
}
