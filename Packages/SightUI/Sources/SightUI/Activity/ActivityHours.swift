// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The hours of the clock that the lines of a long day stand in (F2, Very much; views.md §13.8). The timeline's headers
/// and whoever names the programs of an hour both ask this, so a header names the programs of its own lines.
public enum ActivityHours {
    /// A day with more lines than this when its form is chosen (`ActivityDayForms`) is told by hour (the lead's ruling
    /// D9 on M2-11).
    public static let linesAbove = 200

    /// The hour a time stands in, seen from `now`. A time after now (a clock a little ahead) stands in the hour of now.
    public static func hour(of time: Date, now: Date, calendar: Calendar) -> DateInterval {
        calendar.clockHour(holding: min(time, now))
    }

    /// The first moment of the hour each of a timeline's lines stands in, by the line's time, or `nil` for a line of a
    /// day that is not told by hour. `forms` are the days' forms as they were chosen when the page was shown.
    public static func starts(
        of times: [Date],
        now: Date,
        calendar: Calendar,
        forms: ActivityDayForms = ActivityDayForms()
    ) -> [Date?] {
        let lines = linesByDay(times, now: now, calendar: calendar)
        return times.map { time in
            let day = day(of: time, now: now, calendar: calendar)
            return forms.isByHour(day, lines: lines[day, default: 0])
                ? hour(of: time, now: now, calendar: calendar).start : nil
        }
    }

    /// How many lines each day has, by the lines' times and the day's first moment.
    static func linesByDay(_ times: [Date], now: Date, calendar: Calendar) -> [Date: Int] {
        Dictionary(times.map { (day(of: $0, now: now, calendar: calendar), 1) }, uniquingKeysWith: +)
    }

    /// The first moment of the day a time stands in, seen from `now`, whose day a later time is of.
    private static func day(of time: Date, now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: min(time, now))
    }
}
