// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// The time of day in the system format for the locale: "9:40 AM" in US English, "09:40" in a
    /// 24-hour locale.
    ///
    /// A date that cannot be right gives the placeholder: not finite, or outside the years 1970
    /// to 2999 in UTC.
    func clockTime(_ date: Date) -> String {
        guard Self.canFormat(date) else { return Self.placeholder }
        return date.formatted(dateStyle.hour().minute())
    }

    /// The time of day with its seconds, in the system format for the locale: "10:01:12 AM" in US
    /// English, "10:01:12" in a 24-hour locale. The 4× activity table's Time column (B4).
    ///
    /// A date that cannot be right gives the placeholder, as `clockTime(_:)` does.
    func clockTimeWithSeconds(_ date: Date) -> String {
        guard Self.canFormat(date) else { return Self.placeholder }
        return date.formatted(dateStyle.hour().minute().second())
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

    /// The dates the formatters show, in seconds since 1 January 2001 UTC (the instant `Date`
    /// counts from): from the start of 1970 up to the start of 3000. 1970 began 978,307,200
    /// seconds before 2001; 3000 begins 1,030 years of 365 days, plus 250 leap days, after 1970.
    private static let shownSeconds: Range<TimeInterval> = -978_307_200 ..< 31_525_372_800

    /// Whether a date can be right: finite and inside `shownSeconds`.
    ///
    /// Decided on the raw number before Foundation compares or formats the date, so every macOS
    /// version gives the same answer. Comparing `Date` values is not enough: whether a date that
    /// is not a number counts as inside a range differs between Foundation versions.
    private static func canFormat(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSinceReferenceDate
        return seconds.isFinite && shownSeconds.contains(seconds)
    }
}
