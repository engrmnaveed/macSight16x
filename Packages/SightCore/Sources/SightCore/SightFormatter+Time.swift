// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// The time of day in the system format for the locale: "9:40 AM" in US English, "09:40" in a
    /// 24-hour locale.
    ///
    /// A date that cannot be formatted gives the placeholder: not a number, infinite, or outside
    /// `Date.distantPast ... Date.distantFuture`.
    func clockTime(_ date: Date) -> String {
        guard Self.canFormat(date) else { return Self.placeholder }
        return date.formatted(dateStyle.hour().minute())
    }

    /// When something happened: relative within the last hour ("3 min ago"), clock time after.
    ///
    /// Under a minute it counts seconds ("12 seconds ago"). Under a second ago, or less than a
    /// minute ahead of `now` (clocks that differ slightly), it reads "Just now", lowercase in the
    /// middle of a sentence. A time further ahead reads as clock time. The day is not included;
    /// show it with `day(_:now:context:)` where it is not today.
    func timestamp(
        _ date: Date, now: Date, context: FormatStyleCapitalizationContext = .standalone
    ) -> String {
        guard Self.canFormat(date), Self.canFormat(now) else { return Self.placeholder }
        let age = now.timeIntervalSince(date)
        if age < 1, age > -60 {
            return context == .middleOfSentence ? "just now" : "Just now"
        }
        guard age >= 0, age < 3600 else { return clockTime(date) }
        return duration(.seconds(age)) + " ago"
    }

    /// The day a time falls on: "Today", "Yesterday", or the date ("Mar 12" in US English), with
    /// the year when it is not this year ("Jun 9, 2025").
    ///
    /// In the middle of a sentence the relative days are lowercase: "Last checked today at 09:02".
    /// A date that cannot be formatted gives the placeholder.
    func day(_ date: Date, now: Date, context: FormatStyleCapitalizationContext = .standalone) -> String {
        guard Self.canFormat(date), Self.canFormat(now) else { return Self.placeholder }
        let inSentence = context == .middleOfSentence
        if calendar.isDate(date, inSameDayAs: now) {
            return inSentence ? "today" : "Today"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday)
        {
            return inSentence ? "yesterday" : "Yesterday"
        }
        var style = dateStyle
        style.capitalizationContext = context
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(style.month(.abbreviated).day())
        }
        return date.formatted(style.year().month(.abbreviated).day())
    }
}

extension SightFormatter {
    /// A date style with this formatter's locale, calendar and time zone, and no fields yet.
    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
    }

    /// Whether Foundation formats the date correctly. Past this range it gives wrong dates, and a
    /// date that is not a number fails every comparison, so it is outside the range too.
    private static func canFormat(_ date: Date) -> Bool {
        (Date.distantPast ... Date.distantFuture).contains(date)
    }
}
