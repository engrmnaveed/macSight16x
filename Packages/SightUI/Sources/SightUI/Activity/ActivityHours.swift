// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The hours of the clock that the lines of a long day stand in (F2, Very much; views.md §13.8). The timeline's headers
/// and whoever names the programs of an hour both ask this, so a header names the programs of its own lines.
public enum ActivityHours {
    /// A day with more lines than this is told by hour (the lead's ruling D9 on M2-11).
    public static let linesAbove = 200

    /// The hour a time stands in, seen from `now`. A time after now (a clock a little ahead) stands in the hour of now.
    public static func hour(of time: Date, now: Date, calendar: Calendar) -> DateInterval {
        calendar.clockHour(holding: min(time, now))
    }

    /// The first moment of the hour each of a timeline's lines stands in, by the line's time, or `nil` for a line of a
    /// day that is not told by hour.
    public static func starts(of times: [Date], now: Date, calendar: Calendar) -> [Date?] {
        guard times.count > linesAbove else { return times.map { _ in nil } }
        let days = times.map { calendar.startOfDay(for: min($0, now)) }
        let counts = Dictionary(days.map { ($0, 1) }, uniquingKeysWith: +)
        return zip(times, days).map { time, day in
            counts[day, default: 0] > linesAbove ? hour(of: time, now: now, calendar: calendar).start : nil
        }
    }
}
