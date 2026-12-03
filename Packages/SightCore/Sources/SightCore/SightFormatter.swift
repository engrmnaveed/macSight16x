// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Turns sizes, rates, durations, percentages and times into the text people read (copy guide §7).
///
/// The locale, calendar and time zone are given to it and never read from the machine here, so
/// the same input gives the same text everywhere. The app passes the person's settings
/// (`.autoupdatingCurrent`); tests pass fixed ones. Digits, separators and clock formats follow
/// the locale. Unit words ("MB", "min", "ago") are US English, the base localization.
public struct SightFormatter: Sendable {
    /// Shown in place of a value that cannot be right: negative, not a number, or out of range.
    public static let placeholder = "\u{2014}"

    /// The locale that sets digits, separators and the clock format.
    public let locale: Locale

    /// The calendar used to decide which day a time falls on. Its time zone is `timeZone`.
    public let calendar: Calendar

    /// The time zone that clock times and days are read in.
    public let timeZone: TimeZone

    /// Makes a formatter for the given locale, calendar and time zone.
    public init(locale: Locale, calendar: Calendar, timeZone: TimeZone) {
        var calendar = calendar
        calendar.timeZone = timeZone
        self.locale = locale
        self.calendar = calendar
        self.timeZone = timeZone
    }

    /// A whole number with the locale's digits and grouping ("1,000").
    func integer(_ value: Int64) -> String {
        IntegerFormatStyle<Int64>(locale: locale).format(value)
    }
}
