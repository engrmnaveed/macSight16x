// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words for when something was last seen, inside a sentence (`WordsKey` says how they are looked up): the
/// formatter's timestamp, relative within the last hour, and otherwise the clock time with its day when that is not
/// today, so that another day reads as another day (copy guide §7; the lead's ruling R7 on M2-10). All are proposals.
enum WhenPhrase: WordsKey {
    /// "at 10:01", earlier today.
    case atTime
    /// "yesterday at 23:58". The arguments are the formatter's day and clock time.
    case dayAtTime
    /// "on Dec 9 at 23:58". The arguments are the formatter's day and clock time.
    case onDayAtTime

    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .atTime:
            LocalizedStringResource("at \(first)", comment: "When, earlier today. The argument is a clock time.")
        case .dayAtTime:
            LocalizedStringResource(
                "\(first) at \(second)",
                comment: "When, yesterday. The arguments are 'yesterday' and a clock time."
            )
        case .onDayAtTime:
            LocalizedStringResource(
                "on \(first) at \(second)",
                comment: "When, before yesterday. The arguments are a date ('Dec 9') and a clock time."
            )
        }
    }

    /// When `date` was, seen from `now`: "4 min ago" or "just now" within the last hour, as the formatter's timestamp
    /// gives it; "at 10:01" earlier today; "yesterday at 23:58"; "on Dec 9 at 23:58". `nil` when the formatter cannot
    /// show the date.
    static func moment(_ date: Date, now: Date, formatter: SightFormatter) -> String? {
        let stamp = formatter.timestamp(date, now: now, context: .middleOfSentence)
        guard stamp != SightFormatter.placeholder, let time = time(date, now: now, formatter: formatter)
        else { return nil }
        // The timestamp is the clock time itself unless it is relative.
        return stamp == formatter.clockTime(date) ? time : stamp
    }

    /// When `date` was by the clock, however short ago: "at 10:01" today; "yesterday at 23:58"; "on Dec 9 at 23:58".
    /// `nil` when the formatter cannot show the date.
    static func time(_ date: Date, now: Date, formatter: SightFormatter) -> String? {
        let clock = formatter.clockTime(date)
        guard clock != SightFormatter.placeholder else { return nil }
        let calendar = formatter.calendar
        if calendar.isDate(date, inSameDayAs: now) {
            return atTime.text(clock)
        }
        let day = formatter.day(date, now: now, context: .middleOfSentence)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        if let yesterday, calendar.isDate(date, inSameDayAs: yesterday) {
            return dayAtTime.text(day, clock)
        }
        return onDayAtTime.text(day, clock)
    }

    /// When `date` was by the clock, for words that put "since" before it: "10:01" today; "yesterday at 23:58"; "Dec 9
    /// at 23:58". `nil` when the formatter cannot show the date.
    static func since(_ date: Date, now: Date, formatter: SightFormatter) -> String? {
        let clock = formatter.clockTime(date)
        guard clock != SightFormatter.placeholder else { return nil }
        guard !formatter.calendar.isDate(date, inSameDayAs: now) else { return clock }
        let day = formatter.day(date, now: now, context: .middleOfSentence)
        return day == SightFormatter.placeholder ? nil : dayAtTime.text(day, clock)
    }
}
