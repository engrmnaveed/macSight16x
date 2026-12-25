// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCore
import Testing

/// The hour of the clock a time falls in, by the calendar's time zone, on ordinary days and on the two days of a year
/// that have an hour more or less.
struct ClockHourTests {
    private static func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    private static func date(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }

    /// Zones a whole hour, a half hour and three quarters of an hour from UTC: the hour is the one the clock there
    /// shows, from its start up to the next one's.
    @Test(arguments: [
        ("UTC", "2026-12-09T09:00:00Z"), ("Asia/Karachi", "2026-12-09T09:00:00Z"),
        ("Asia/Kolkata", "2026-12-09T09:30:00Z"), ("Asia/Kathmandu", "2026-12-09T09:15:00Z"),
    ])
    func `an hour is the one the clock shows`(zone: String, start: String) throws {
        let calendar = try Self.calendar(zone)
        let start = try Self.date(start)
        let hour = DateInterval(start: start, duration: 3600)
        for minute in [0, 1, 30, 59] {
            #expect(calendar.clockHour(holding: start.addingTimeInterval(Double(minute) * 60 + 0.5)) == hour)
        }
        #expect(calendar.clockHour(holding: start) == hour, "its first moment is its own")
        #expect(calendar.clockHour(holding: hour.end).start == hour.end, "its end is the next one's")
        #expect(calendar.clockHour(holding: start.addingTimeInterval(-0.001)).end == start)
    }

    /// In New York the clock goes back at 2 AM on 1 November 2026, so it shows 1 AM twice: two hours, one after the
    /// other, and never one of two.
    @Test func `the hour that comes twice in autumn is two hours`() throws {
        let calendar = try Self.calendar("America/New_York")
        let first = try Self.date("2026-11-01T05:00:00Z")
        let second = first.addingTimeInterval(3600)
        #expect(calendar.component(.hour, from: first) == 1 && calendar.component(.hour, from: second) == 1)
        for (start, moments) in [(first, [0.0, 1800, 3599]), (second, [0.0, 1800, 3599])] {
            for moment in moments {
                #expect(calendar.clockHour(holding: start.addingTimeInterval(moment))
                    == DateInterval(start: start, duration: 3600))
            }
        }
        #expect(calendar.clockHour(holding: second.addingTimeInterval(3600)).start == second.addingTimeInterval(3600))
        #expect(calendar.clockHour(holding: first.addingTimeInterval(-1)).end == first)
    }

    /// In spring the clock goes from 2 AM to 3 AM: the hour before the change ends where the next begins.
    @Test func `the hour before the clock goes on is an hour`() throws {
        let calendar = try Self.calendar("America/New_York")
        let start = try Self.date("2026-03-08T06:00:00Z")
        #expect(calendar.component(.hour, from: start) == 1)
        #expect(calendar.clockHour(holding: start.addingTimeInterval(600)) == DateInterval(
            start: start, duration: 3600
        ))
        let next = start.addingTimeInterval(3600)
        #expect(calendar.component(.hour, from: next) == 3 && calendar.clockHour(holding: next).start == next)
    }

    /// Lord Howe's clock changes by half an hour, and the hours on the two sides of a change lie over each other by
    /// that much. A moment is still in one hour, and a later moment never in an earlier one.
    @Test(arguments: ["2026-04-04T10:00:00Z", "2026-10-03T10:00:00Z"])
    func `where the clock changes by half an hour a moment is still in one hour`(from: String) throws {
        let calendar = try Self.calendar("Australia/Lord_Howe")
        let from = try Self.date(from)
        var latest = Date.distantPast
        for minute in stride(from: 0.0, to: 12 * 60, by: 5) {
            let moment = from.addingTimeInterval(minute * 60)
            let hour = calendar.clockHour(holding: moment)
            #expect(hour.start <= moment && moment < hour.end && hour.start >= latest)
            latest = hour.start
        }
    }

    @Test(arguments: ["America/New_York", "Asia/Kathmandu", "Europe/London"])
    func `every moment of a year is in one hour, and the hours meet`(zone: String) throws {
        let calendar = try Self.calendar(zone)
        var hour = try calendar.clockHour(holding: Self.date("2026-01-01T00:00:00Z"))
        let end = try Self.date("2027-01-01T00:00:00Z")
        while hour.start < end {
            #expect(hour.duration == 3600)
            let middle = hour.start.addingTimeInterval(hour.duration / 2)
            #expect(calendar.clockHour(holding: middle) == hour, "\(hour.start)")
            let next = calendar.clockHour(holding: hour.end)
            #expect(next.start == hour.end, "\(hour.end)")
            hour = next
        }
    }
}
