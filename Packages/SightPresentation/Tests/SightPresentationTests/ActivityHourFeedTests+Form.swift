// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// When the feed chooses whether a day is told by hour: each time Activity comes into sight, and never while it is
/// (views.md §13.8).
extension ActivityHourFeedTests {
    /// A day near two hundred lines. By 8:00 it has two hundred lines, one for each of 25 programs in each hour, and
    /// one more of a connection that one of them has had open since 3:10. At 8:01 that is over, and its line has joined
    /// the program's line of its hour: 200. At 8:02 a program is connected anew: 201 again.
    private static func dayNearTheLimit() throws -> @Sendable (Date) -> [BurstGrouper.Input] {
        let subjects = try LookedDay().subjects.prefix(25)
        var changes = LookedDay.looks
        for hour in 0 ..< 8 {
            for (place, subject) in subjects.enumerated() {
                let first = Double(hour * 60 + place)
                try changes.append(LookedDay.connection(
                    ConnectionID(rawValue: UUID()), of: subject, to: UInt8(place + 1), seen: first ... first + 0.5,
                    isOver: true
                ))
            }
        }
        let held = ConnectionID(rawValue: UUID())
        try changes += [
            LookedDay.connection(held, of: subjects[7], to: 200, seen: 190 ... 480, isOver: false),
            LookedDay.connection(held, of: subjects[7], to: 200, seen: 190 ... 480.5, isOver: true),
            LookedDay.connection(
                ConnectionID(rawValue: UUID()), of: subjects[8], to: 9, seen: 481.5 ... 482, isOver: false
            ),
        ]
        let all = changes
        return { now in
            let minute = now.timeIntervalSince(LookedDay.start) / 60
            return all.dropLast(minute < 481 ? 2 : minute < 482 ? 1 : 0) + [LookedDay.watermark(minute)]
        }
    }

    /// What a page has: how many lines, under how many headers, how many of those are hours, how many rows are in sight
    /// with nothing opened or closed by a person, and for how many hours it has the programs' names.
    private struct Page: Equatable {
        var lines: Int
        var headers: Int
        var hours: Int
        var rows: Int
        var named: Int
    }

    private static func page(_ feed: ActivityFeed) async throws -> Page {
        let timeline = try await Sampled.read(feed)
        let groups = groups(timeline)
        return Page(
            lines: timeline.lines.count, headers: groups.count, hours: groups.count { $0.hour != nil },
            rows: groups.reduce(0) { $0 + $1.shown(isOpen: ActivityOpened().isOpen($1)).count },
            named: groups.count { $0.programs != nil }
        )
    }

    /// One connection ends, and the day has 200 lines where it had 201. Under the person's eyes eight closed hours and
    /// one row must not become one header and 200 rows.
    @Test func `a day told by hour stays so while the page is shown`() async throws {
        let clock = Clock(LookedDay.moment(480))
        let feed = try Sampled.feed(ActivitySource(inputs: Self.dayNearTheLimit()), clock)
        #expect(try await Self.page(feed) == Page(lines: 201, headers: 8, hours: 8, rows: 1, named: 8))
        clock.set(LookedDay.moment(481))
        #expect(try await Self.page(feed) == Page(lines: 200, headers: 8, hours: 8, rows: 0, named: 8))
        // The table between, which has no hours, leaves the choice where it is.
        #expect(try await Sampled.read(feed, depth: .detail).forms == ActivityDayForms())
        #expect(try await Self.page(feed).hours == 8)
        clock.set(LookedDay.moment(482))
        #expect(try await Self.page(feed) == Page(lines: 201, headers: 9, hours: 9, rows: 1, named: 9))
    }

    /// Nor does a day that was told whole fold its hours over the lines that a person is reading.
    @Test func `a day told whole stays so while the page is shown`() async throws {
        let clock = Clock(LookedDay.moment(481))
        let feed = try Sampled.feed(ActivitySource(inputs: Self.dayNearTheLimit()), clock)
        #expect(try await Self.page(feed) == Page(lines: 200, headers: 1, hours: 0, rows: 200, named: 0))
        clock.set(LookedDay.moment(482))
        #expect(try await Self.page(feed) == Page(lines: 201, headers: 2, hours: 0, rows: 201, named: 0))
    }

    /// Coming back to the page chooses again, by the lines the day has then, at whichever depth it came into sight.
    @Test(arguments: [Depth.glance, .detail])
    func `a page shown again is told as its day is then`(depth: Depth) async throws {
        let clock = Clock(LookedDay.moment(480))
        let feed = try Sampled.feed(ActivitySource(inputs: Self.dayNearTheLimit()), clock)
        #expect(try await Self.page(feed).hours == 8)
        for (minute, hours) in [(481.0, 0), (482, 9)] {
            feed.setShown(false)
            clock.set(LookedDay.moment(minute))
            _ = try await Sampled.read(feed, depth: depth)
            #expect(try await Self.page(feed).hours == hours, "minute \(minute)")
        }
    }
}
