// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The 4× table's fix round (views.md §13.10): the Time column with seconds, the narrow window's rule, and the host cut
/// at its head.
extension ActivityTableGeometryTests {
    /// The widest clock time with seconds fits the Time column, in US English and in a 24-hour clock, and the column
    /// is no wider than it needs (the lead's ruling F3; the review measured 75 for "10:01:12 AM").
    @Test func `the time column fits the widest time with seconds`() throws {
        let start = Calendar(identifier: .gregorian).startOfDay(for: ActivitySamples.now)
        var british = FixedRendering.formatter
        british = SightFormatter(
            locale: Locale(identifier: "en_GB"),
            calendar: british.calendar,
            timeZone: british.timeZone
        )
        let times = (0 ..< 24).flatMap { hour in
            [FixedRendering.formatter, british].map {
                $0.clockTimeWithSeconds(start.addingTimeInterval(Double(hour) * 3600 + 59 * 60 + 59))
            }
        }
        #expect(times.contains("10:59:59\u{202F}PM") && times.contains("22:59:59"))
        let rects = WindowCheck.rects(of: VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Set(times)).sorted(), id: \.self) { time in
                Text(verbatim: time).sightType(.dataSmall).fixedSize().frameProbe("time.\(time)")
            }
        })
        let widest = try #require(rects.filter { $0.key.hasPrefix("time.") }.max { $0.value.width < $1.value.width })
        #expect(widest.value.width <= ActivityLayout.timeColumn, "\(widest.key) is \(widest.value.width) wide")
        #expect(widest.value.width > ActivityLayout.timeColumn - 2, "no wider than it needs: \(widest.value.width)")
        let drawn = try #require(self.rects()["row.0.time"])
        #expect(drawn.width <= ActivityLayout.timeColumn)
    }

    /// The amounts leave a row too narrow for all seven columns: exactly when, with them and with Destination at its
    /// floor, What happened would fall under its floor (the lead's ruling F2). What happened keeps its floor at every
    /// width from the smallest window's, and the columns fill the row.
    @Test func `in a narrow row the amounts leave, and What happened keeps its floor`() {
        let fixed = ActivityLayout.timeColumn + ActivityLayout.actorColumn + ActivityLayout.verdictColumn
        let threshold = 24 + 72 + fixed + 2 * ActivityLayout.amountColumn + ActivityLayout.destinationMinimum
            + ActivityLayout.whatMinimum
        #expect(threshold == 824)
        #expect(ActivityLayout.showsAmounts(width: threshold))
        #expect(!ActivityLayout.showsAmounts(width: threshold - 0.5))
        let smallest = WindowLayout.detailSize(window: WindowLayout.minimumSize).width - 48
        #expect(smallest == 704)
        for width in stride(from: smallest, through: 1400, by: 4) {
            let widths = ActivityLayout.tableColumns(width: width)
            let shows = ActivityLayout.showsAmounts(width: width)
            #expect(widths.count == (shows ? 7 : 5), "\(width)")
            #expect(widths[2] >= ActivityLayout.whatMinimum, "What happened at \(width): \(widths[2])")
            #expect(widths[3] >= ActivityLayout.destinationMinimum && widths[3] <= ActivityLayout.destinationColumn)
            let filled = widths.reduce(0, +) + CGFloat(widths.count - 1) * 12 + 24
            #expect(abs(filled - width) <= 0.5, "the columns fill a row of \(width)")
        }
        #expect(ActivityLayout.tableColumns(width: smallest) == [76, 124, 120, 192, 120])
        #expect(ActivityLayout.tableColumns(width: 2000)[3] == ActivityLayout.destinationColumn)
        #expect(ActivityLayout.tableColumns(width: 2000)[2] > 1000)
    }

    /// At the smallest window the header and every row draw five columns, What happened at its floor, and the rest in
    /// place, in the newest first order the section starts with (an order by Sent chosen there is the next test's).
    @Test func `at the smallest window the table draws five columns`() throws {
        let narrow = WindowLayout.detailSize(window: WindowLayout.minimumSize)
        let rects = rects(size: narrow)
        let card = try #require(rects["card"])
        #expect(card.width == 704)
        #expect(rects["header.sent"] == nil && rects["header.received"] == nil)
        for place in rowPlaces(rects) {
            #expect(rects["row.\(place).sent"] == nil && rects["row.\(place).received"] == nil)
            let what = try #require(rects["row.\(place).what"])
            #expect(what.minX == card.minX + 12 + 76 + 12 + 124 + 12)
            expectRect(rects, "row.\(place).destination", left: what.minX + 120 + 12)
            expectRect(rects, "row.\(place).verdict", left: card.maxX - 12 - 120)
        }
        expectRect(rects, "header.verdict", left: card.maxX - 12 - 120)
        #expect(rects["header.time.sorted"] != nil)
    }

    /// The view draws the order in force (the fix check's N-a): with the order by Sent chosen, at the smallest window,
    /// where Sent is not shown, Time is marked and the rows are the newest first; at the first window Sent is marked
    /// and the rows are by Sent, the largest first.
    @Test func `the view draws the order in force, with an order by Sent chosen`() throws {
        let bySent = ActivitySort(column: .sent, isAscending: false)
        let rows = ActivityTableSamples.rows
        #expect(bySent.sorted(rows).map(\.id) != rows.map(\.id), "the two orders differ")
        let sizes = [
            (WindowLayout.detailSize(window: WindowLayout.minimumSize), "time", rows.map(\.id)),
            (ActivityPreviewContent.first, "sent", bySent.sorted(rows).map(\.id)),
        ]
        for (size, marked, order) in sizes {
            let view = ActivityTableView(ActivityTableSamples.timeline, sort: .constant(bySent))
                .environment(\.activityTimelineScrolls, false)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            let rects = WindowCheck.rects(of: view)
            for column in ["time", "actor", "destination", "sent", "received", "verdict"] {
                #expect((rects["header.\(column).sorted"] != nil) == (column == marked), "\(column) at \(size.width)")
            }
            let drawn = try rows.map { row in
                try (row.id, #require(rects["row.id.\(row.id.rawValue)"], "\(row.id)").minY)
            }
            #expect(drawn.sorted { $0.1 < $1.1 }.map(\.0) == order, "the rows' order at \(size.width)")
        }
    }

    /// One width decides and lays out (the fix check's N-b): in the band just above the narrowest row that shows the
    /// amounts, and just under it, the amounts are drawn exactly when the columns drawn hold them, What happened keeps
    /// its floor, and the Verdict ends at the row's end.
    @Test func `just above and under the threshold, the amounts agree with the columns drawn`() throws {
        let threshold = ActivityLayout.amountsRowWidth
        #expect(threshold == 824)
        for offset in [-1, 0, 1, 8, 15, 16] as [CGFloat] {
            let size = CGSize(width: threshold + 48 + offset, height: ActivityPreviewContent.first.height)
            let rects = rects(size: size)
            let card = try #require(rects["card"])
            let shows = rects["header.sent"] != nil
            #expect(shows == (offset >= 0), "the amounts at a row of \(card.width)")
            #expect(ActivityLayout.showsAmounts(width: card.width) == shows)
            let widths = ActivityLayout.tableColumns(width: card.width, showsAmounts: shows)
            for place in rowPlaces(rects) {
                #expect((rects["row.\(place).sent"] != nil) == shows, "row \(place) at \(card.width)")
                let what = try #require(rects["row.\(place).what"])
                let destination = try #require(rects["row.\(place).destination"])
                #expect(destination.minX - 12 - what.minX >= ActivityLayout.whatMinimum - 0.5, "at \(card.width)")
                #expect(abs(destination.minX - 12 - what.minX - widths[2]) <= 0.5, "at \(card.width)")
                expectRect(rects, "row.\(place).verdict", left: card.maxX - 12 - ActivityLayout.verdictColumn)
            }
        }
    }

    /// The host beneath the destination is cut at its head, so its end, which says whose it is, stays (the lead's
    /// ruling F1); every other cell is cut at its end. Drawn at the smallest window: the long host starts with the
    /// ellipsis, whose ink sits only at the baseline, and ends with a letter, whose ink reaches the x-height.
    @Test func `the host is cut at its head, and what is drawn ends with the host's end`() throws {
        #expect(ActivityTableRowView.truncation(.dataSmall) == .head)
        #expect(ActivityTableRowView.truncation(.data) == .head, "the detail strip's Host")
        #expect(ActivityTableRowView.truncation(.body) == .tail)
        let hosts = ["api.github.com.evil.example", "accounts.google.com.verify-login.example"]
        let rows = hosts.enumerated().map { index, host in
            ActivityTableSamples.Sample(
                id: UInt64(index + 1), actor: .other, secondsAgo: Double(index + 1) * 60, who: "Zed",
                what: [.words("Exchanged data with "), .name(host)], destination: [.words("Not recognized")],
                host: [.name(host)], sent: ActivityTableSamples.notKnown, received: ActivityTableSamples.notKnown,
                verdict: .allowed, verdictText: "Allowed",
                sentence: [.name("Zed"), .words(" talked to "), .name(host), .words(".")],
                firstSeen: ActivityTableSamples.seenBefore
            ).row
        }
        let timeline = ActivityTimeline(lines: [], rows: rows, now: ActivitySamples.now, depth: .detail)
        let narrow = WindowLayout.detailSize(window: WindowLayout.minimumSize)
        let view = ActivityPreviewContent.content(.timeline(timeline), depth: .detail, size: narrow)
        let rects = WindowCheck.rects(of: view)
        let pixels = try WindowCheck.pixels(of: view, scheme: .light)
        let background = rgba(.surface1, .light)
        // Rows are newest first: the first sample host is the first row.
        for (place, host) in hosts.enumerated() {
            let drawn = try #require(rects["row.\(place).host"], "\(host)")
            let column = ActivityLayout.tableColumns(width: 704)[3]
            #expect(drawn.width <= column + 0.5, "\(host) stays in its column")
            let last = inkHeight(
                pixels,
                in: CGRect(x: drawn.maxX - 4, y: drawn.minY, width: 4, height: drawn.height),
                background: background
            )
            #expect(last >= 8, "\(host): the last glyph drawn is a letter, \(last) pixels of ink")
            if host.count > 30 {
                let first = inkHeight(
                    pixels,
                    in: CGRect(x: drawn.minX, y: drawn.minY, width: 4, height: drawn.height),
                    background: background
                )
                #expect(first > 0 && first <= 4, "\(host): cut at its head, \(first) pixels of ink")
            }
        }
    }

    /// How many rows of pixels, at 2×, hold ink in a rectangle given in points.
    func inkHeight(_ pixels: Pixels, in rect: CGRect, background: [Int]) -> Int {
        let columns = Int(rect.minX * 2) ..< Int(rect.maxX * 2)
        return (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).count { row in
            columns.contains { column in
                let pixel = pixels[column, row] ?? background
                return zip(pixel.prefix(3), background).contains { abs($0 - $1) > 60 }
            }
        }
    }
}
