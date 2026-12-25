// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The geometry of what opens in the timeline (views.md §13.8), which no frame draws: a line's addresses under it, an
/// hour's header that folds, and the chevron's space, which only a timeline with something to open has.
@MainActor
struct ActivityOpenGeometryTests {
    private static let openRow = ActivitySamples.openLine.rowID

    private static func rects(
        _ timeline: ActivityTimeline,
        width: CGFloat = ActivityPreviewContent.first.width,
        opened: ActivityOpened = ActivityOpened()
    ) -> [String: CGRect] {
        WindowCheck.rects(of: ActivityPreviewContent.whole(timeline, width: width, opened: opened))
    }

    /// The place of the open line in `looks`.
    private static let place = ActivitySamples.looks.lines.firstIndex { $0.id == ActivitySamples.openLine.id } ?? -1

    // MARK: A line that opens

    /// Every mark, sentence and time stands on one line down the page, whether or not its own row opens.
    @Test func `every row keeps the chevron's space where any row opens`() throws {
        let rects = Self.rects(ActivitySamples.looks)
        let count = ActivitySamples.looks.lines.count + ActivitySamples.looks.gaps.count
        for place in 0 ..< count {
            let row = try #require(rects["row.\(place)"])
            expectRect(rects, "row.\(place)", height: 36)
            expectRect(rects, "row.\(place).mark", left: row.minX + 16 + 12 + 12, width: 20)
            expectRect(rects, "row.\(place).sentenceColumn", left: row.minX + 72)
            expectRect(rects, "row.\(place).timeColumn", right: row.maxX - 16)
        }
        let chevrons = (0 ..< count).filter { rects["row.\($0).chevron"] != nil }
        let opens = ActivitySamples.looks.lines.enumerated().filter { $0.element.addresses != nil }.map(\.offset)
        // The gap's line stands before the last line, which opens too.
        #expect(chevrons == opens.dropLast() + [count - 1])
        let chevron = try #require(rects["row.\(Self.place).chevron"])
        let row = try #require(rects["row.\(Self.place)"])
        #expect(abs(chevron.midX - (row.minX + 16 + 6)) <= 1 && abs(chevron.midY - row.midY) <= 1)
        #expect(rects.keys.allSatisfy { !$0.contains(".address") }, "nothing is open to begin with")
    }

    /// Opening a line moves nothing it already shows: the addresses stand under it, from the sentence's own edge, each
    /// on one line with its times on a second edge, and what follows moves down by their height.
    @Test func `a line's addresses stand under it, in two columns`() throws {
        let closed = Self.rects(ActivitySamples.looks)
        let rects = Self.rects(ActivitySamples.looks, opened: ActivityOpened(lines: [Self.openRow]))
        let row = "row.\(Self.place)"
        for name in closed.keys where name == row || name.hasPrefix("\(row).") {
            #expect(rects[name] == closed[name] || name.hasSuffix(".chevron"), "\(name)")
        }
        let summary = try #require(rects[row])
        let block = try #require(rects["\(row).addresses"])
        #expect(abs(block.minY - summary.maxY) <= 0.5)
        let listed = ActivitySamples.claudeAddresses.listed.count
        let first = try #require(rects["\(row).address.0"])
        let times = try #require(rects["\(row).address.0.time"])
        #expect(abs(first.minX - (summary.minX + 72)) <= 0.5)
        var bottom = block.minY
        for index in 0 ..< listed {
            let address = try #require(rects["\(row).address.\(index)"])
            let time = try #require(rects["\(row).address.\(index).time"])
            #expect(address.minX == first.minX && time.minX == times.minX, "\(index)")
            #expect(time.minX >= address.maxX + 16 - 0.5)
            #expect(index == 0 || min(address.minY, time.minY) >= bottom + 4 - 1, "\(index)")
            bottom = max(address.maxY, time.maxY)
        }
        #expect(abs(block.maxY - (bottom + 12)) <= 1)
        #expect(rects["\(row).address.\(listed)"] == nil && rects["\(row).more"] == nil)
        let next = "row.\(Self.place + 1)"
        let (before, after) = try (#require(closed[next]), #require(rects[next]))
        #expect(abs(after.minY - before.minY - block.height) <= 0.5)
    }

    /// How many more there are stands under the last, on the addresses' edge.
    @Test func `how many more there are stands under the last address`() throws {
        let addresses = ActivityAddresses(
            listed: [ActivitySamples.seen("198.51.100.40", 5, 4)], more: "150 more addresses"
        )
        let rects = WindowCheck.rects(
            of: ActivityAddressRows(addresses: addresses, now: ActivitySamples.now, place: 0).frame(width: 600)
        )
        let (address, more) = try (#require(rects["row.0.address.0"]), #require(rects["row.0.more"]))
        #expect(abs(more.minX - address.minX) <= 0.5 && more.minY > address.maxY)
    }

    /// An address is never cut, nor when it was seen, at the smallest window and with the longest of each.
    @Test func `the longest address and times fit the smallest window`() throws {
        let addresses = ActivityAddresses(listed: [
            ActivitySamples.seen("2001:db8:ffff:ffff:ffff:ffff:ffff:ffff", 610, 600),
            ActivitySamples.seen("192.0.2.1", 610, nil),
        ], more: nil)
        let insets = ActivityLayout.belowChips
        let width = ActivityDetailStripTests.minimum.width - insets.leading - insets.trailing
        let rects = WindowCheck.rects(
            of: ActivityAddressRows(addresses: addresses, now: ActivitySamples.now, place: 0).frame(width: width)
        )
        let (address, time) = try (#require(rects["row.0.address.0"]), #require(rects["row.0.address.0.time"]))
        #expect(address.height <= 18.5 && time.height <= 18.5, "each on one line")
        #expect(time.maxX <= width - 16 + 0.5, "the times end at \(time.maxX) of \(width)")
    }

    // MARK: An hour that folds

    @Test func `an hour's header is a compact row, with its programs while it is closed`() throws {
        let rects = Self.rects(ActivitySamples.longDay)
        let card = try #require(rects["card"])
        #expect((0 ..< 11).allSatisfy { rects["group.\($0)"] != nil })
        for place in 0 ..< 11 {
            let header = try #require(rects["group.\(place)"])
            expectRect(rects, "group.\(place)", left: card.minX, width: card.width, height: 28)
            expectRect(rects, "group.\(place).heading", left: header.minX + 40)
            let count = try #require(rects["group.\(place).count"])
            #expect(abs(count.maxX - (header.maxX - 16)) <= 0.5)
            #expect(rects["group.\(place).chevron"] != nil)
            // The present hour, and 6 AM's, in which something is still connected.
            let isOpen = place == 0 || place == 4
            #expect((rects["group.\(place).programs"] == nil) == isOpen, "\(place)")
            if !isOpen {
                expectRect(rects, "group.\(place).programs", left: header.minX + 40 + 128 + 12)
            }
        }
    }

    /// The present hour's four lines, the 24 of the hour in which something is still connected, and under the closed
    /// hours the gap's line alone. With that hour closed by hand too, a day of 233 lines is no taller than eleven
    /// headers and six rows.
    @Test func `closed hours leave their headers, the gap's line and what is still connected`() throws {
        func rows(_ rects: [String: CGRect]) -> Int {
            rects.keys.count { $0.hasPrefix("row.") && $0.hasSuffix(".line") }
        }
        let rects = Self.rects(ActivitySamples.longDay)
        #expect(rows(rects) == 4 + 24 + 1)
        expectRect(rects, "card", height: 11 * 28 + 10 + 29 * 37)
        let six = [ActivitySamples.hour(6): false]
        let closed = Self.rects(ActivitySamples.longDay, opened: ActivityOpened(hours: six))
        #expect(rows(closed) == 4 + 1 + 1)
        expectRect(closed, "card", height: 11 * 28 + 10 + 6 * 37)
        let hours = [ActivitySamples.hour(9): true, ActivitySamples.hour(10): false]
        let open = Self.rects(
            ActivitySamples.longDay, opened: ActivityOpened(hours: hours.merging(six) { hour, _ in hour })
        )
        #expect(rows(open) == 3 + 24 + 1 + 1)
        #expect(open["group.0.programs"] != nil && open["group.1.programs"] == nil)
        let (header, first) = try (#require(open["group.1"]), #require(open["row.4.line"]))
        #expect(abs(first.minY - header.maxY) <= 0.5, "an hour's rows stand under its own header")
    }

    /// The programs of today's hours start on one line down the page: each hour's words fit their place.
    @Test func `the widest hour of today fits its place`() throws {
        let formatter = FixedRendering.formatter
        let start = formatter.calendar.startOfDay(for: ActivitySamples.now)
        let hours = (0 ..< 24).flatMap { hour in
            let from = formatter.clockTime(start.addingTimeInterval(Double(hour) * 3600))
            let to = formatter.clockTime(start.addingTimeInterval(Double(hour + 1) * 3600))
            return [ActivityText.hour(from: from, to: to, day: nil), ActivityText.hour(from: from, to: nil, day: nil)]
        }
        let rects = WindowCheck.rects(of: VStack(alignment: .leading, spacing: 0) {
            ForEach(hours, id: \.self) { hour in
                Text(verbatim: hour).sightType(.caption).fixedSize().frameProbe("hour.\(hour)")
            }
        })
        let widest = try #require(rects.filter { $0.key.hasPrefix("hour.") }.map(\.value.width).max())
        #expect(widest <= ActivityLayout.hourHeading, "the widest is \(widest)")
        #expect(widest > ActivityLayout.hourHeading - 12, "the place is no wider than it needs")
    }

    /// Long names are cut at their end, on one line, and never run into the count.
    @Test func `long names are cut before the count`() throws {
        let long = Array(repeating: "Software that looks like part of macOS", count: 4).joined(separator: ", ")
        let day = ActivitySamples.longDay
        let names = ActivityCellText(text: long, names: [], spoken: long, style: .caption)
        let timeline = ActivityTimeline(
            lines: day.lines, now: day.now, depth: .glance, programs: day.programs.mapValues { _ in names }
        )
        let rects = Self.rects(timeline, width: ActivityDetailStripTests.minimum.width)
        let (programs, count) = try (#require(rects["group.1.programs"]), #require(rects["group.1.count"]))
        #expect(programs.maxX <= count.minX && programs.height <= 16.5)
        expectRect(rects, "group.1", height: 28)
    }

    /// An hour with nothing to put away keeps the plain header, on the others' edge.
    @Test func `an hour that does not fold is on the others' edge`() throws {
        var lines = ActivitySamples.longDay.lines
        for (place, line) in lines.enumerated() where line.time >= ActivitySamples.hour(10) {
            lines[place] = ActivityStateTests.line(
                1000 + UInt64(place), secondsAgo: ActivitySamples.now.timeIntervalSince(line.time), .new
            )
        }
        let rects = Self.rects(ActivityTimeline(lines: lines, now: ActivitySamples.now, depth: .glance))
        let card = try #require(rects["card"])
        expectRect(rects, "group.0", height: 24)
        #expect(rects["group.0.chevron"] == nil && rects["group.0.count"] != nil)
        expectRect(rects, "group.0.heading", left: card.minX + 40)
        expectRect(rects, "group.1", height: 28)
        expectRect(rects, "group.1.heading", left: card.minX + 40)
    }
}
