// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// The time of day in the system format for the locale: "9:40 AM" in US English, "09:40" in a
    /// 24-hour locale.
    func clockTime(_ date: Date) -> String {
        date.formatted(dateStyle.hour().minute())
    }

    /// When something happened: relative within the last hour ("3 min ago"), clock time after.
    ///
    /// Under a minute it counts seconds ("12 seconds ago"). A time in the future reads as clock
    /// time. The day is not included; show it with `day(_:now:)` where it is not today.
    func timestamp(_ date: Date, now: Date) -> String {
        let age = now.timeIntervalSince(date)
        guard age >= 0, age < 3600 else { return clockTime(date) }
        return duration(.seconds(age)) + " ago"
    }

    /// The day a time falls on: "Today", "Yesterday", or the date ("Mar 12" in US English), with
    /// the year when it is not this year ("Jun 9, 2025").
    func day(_ date: Date, now: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return "Today"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "Yesterday"
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(dateStyle.month(.abbreviated).day())
        }
        return date.formatted(dateStyle.year().month(.abbreviated).day())
    }
}

extension SightFormatter {
    /// A date style with this formatter's locale, calendar and time zone, and no fields yet.
    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
    }
}
