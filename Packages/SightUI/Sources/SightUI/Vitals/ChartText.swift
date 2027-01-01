// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of the System section's charts, in US English, the base localization: the range control, chart titles
/// and their spoken names, a legend key that cannot draw its line, and what a chart says about history it cannot
/// draw. They are the M1-13 plan's proposals (§9), accepted for the copy guide by the lead's ruling,
/// and go into the copy guide with the records pull request.
enum ChartText {
    // MARK: Ranges, as the control shows them

    static let hourShown = String(localized: "1 h", bundle: .module, comment: "Range control: the last hour.")
    static let dayShown = String(localized: "24 h", bundle: .module, comment: "Range control: the last 24 hours.")
    static let weekShown = String(localized: "7 d", bundle: .module, comment: "Range control: the last 7 days.")
    static let monthShown = String(localized: "30 d", bundle: .module, comment: "Range control: the last 30 days.")

    // MARK: Ranges, as VoiceOver reads them in the control

    static let hourSpoken = String(
        localized: "1 hour",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last hour."
    )
    static let daySpoken = String(
        localized: "24 hours",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last 24 hours."
    )
    static let weekSpoken = String(
        localized: "7 days",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last 7 days."
    )
    static let monthSpoken = String(
        localized: "30 days",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last 30 days."
    )

    // MARK: Chart titles

    static let hourTitle = String(
        localized: "Last hour",
        bundle: .module,
        comment: "Title of a chart over the last hour."
    )
    static let dayTitle = String(
        localized: "Last 24 hours",
        bundle: .module,
        comment: "Title of a chart over the last 24 hours."
    )
    static let weekTitle = String(
        localized: "Last 7 days",
        bundle: .module,
        comment: "Title of a chart over the last 7 days."
    )
    static let monthTitle = String(
        localized: "Last 30 days",
        bundle: .module,
        comment: "Title of a chart over the last 30 days."
    )

    // MARK: Chart titles, as VoiceOver reads them after a chart's name

    static let hourTitleSpoken = String(
        localized: "last hour",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last hour, after the chart's name."
    )
    static let dayTitleSpoken = String(
        localized: "last 24 hours",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last 24 hours, after the chart's name."
    )
    static let weekTitleSpoken = String(
        localized: "last 7 days",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last 7 days, after the chart's name."
    )
    static let monthTitleSpoken = String(
        localized: "last 30 days",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last 30 days, after the chart's name."
    )

    // MARK: Legend

    static let keyUnavailable = String(
        localized: "unavailable",
        bundle: .module,
        comment: "After a chart legend key's name, for a line this Mac cannot read. Lowercase: it follows the name."
    )

    // MARK: History the chart cannot draw

    /// Where a chart's record begins: "Recorded since 9:14 AM", "Recorded since yesterday", "Recorded since Dec 9".
    static func recordedSince(_ moment: String) -> String {
        String(
            localized: "Recorded since \(moment)",
            bundle: .module,
            comment: "Caption under a chart whose history begins inside its range. The argument is a time or a day."
        )
    }

    static let historyNotOpen = String(
        localized: "Sight couldn't open its history, so only the last hour is shown.",
        bundle: .module,
        comment: "Caption under a chart when the history of vitals could not be opened (or demo mode has none)."
    )
    static let historyNotRead = String(
        localized: "Sight couldn't read its history, so only the last hour is shown.",
        bundle: .module,
        comment: "Caption under a chart when reading the history of vitals failed."
    )

    /// No history, and the sampler has read less than the last hour: "Sight couldn't open its history, so this chart
    /// shows only what it has read since 10:03 AM." Sight is named once in the sentence (ruling E5).
    static func historyNotOpen(since moment: String) -> String {
        String(
            localized: "Sight couldn't open its history, so this chart shows only what it has read since \(moment).",
            bundle: .module,
            comment: "Caption under a chart when the history of vitals could not be opened. The argument is a time."
        )
    }

    /// A failed read of history, and the sampler has read less than the last hour.
    static func historyNotRead(since moment: String) -> String {
        String(
            localized: "Sight couldn't read its history, so this chart shows only what it has read since \(moment).",
            bundle: .module,
            comment: "Caption under a chart when reading the history of vitals failed. The argument is a time."
        )
    }

    static let historyNotOpenNothingRead = String(
        localized: "Sight couldn't open its history, and has read nothing for this chart yet.",
        bundle: .module,
        comment: "Caption under a chart when the history of vitals could not be opened and nothing has been read."
    )
    static let historyNotReadNothingRead = String(
        localized: "Sight couldn't read its history, and has read nothing for this chart yet.",
        bundle: .module,
        comment: "Caption under a chart when reading the history of vitals failed and nothing has been read."
    )

    /// One line lacks history. Its name is the chart key, and the time belongs to the first point drawn.
    static func missingLine(_ name: String, since moment: String?) -> String {
        guard let moment else {
            return String(
                localized: "\(name): Sight couldn't read its history. No readings yet.",
                bundle: .module,
                comment: "Under a chart. The argument names the line with no readings, such as Sent."
            )
        }
        return String(
            localized: "\(name): Sight couldn't read its history. Only readings since \(moment) are shown.",
            bundle: .module,
            comment: "Under a chart. The arguments name the line and the time of its first visible reading."
        )
    }

    // MARK: Breaks in a line

    static let breakExplanation = String(
        localized: "A break in a line is a time when nothing was read.",
        bundle: .module,
        comment: "Shown once under the charts while any of them has a break in its line."
    )

    /// VoiceOver: one break in a line, with its times: "No readings from 1:10 AM to 6:55 AM."
    static func noReadings(from: String, to: String) -> String {
        String(
            localized: "No readings from \(from) to \(to).",
            bundle: .module,
            comment: "VoiceOver: a break in a chart's line. The arguments are formatted times, with a day if not today."
        )
    }

    /// VoiceOver: a break that lasts until now: "No readings since 9:55 AM."
    static func noReadingsSince(_ from: String) -> String {
        String(
            localized: "No readings since \(from).",
            bundle: .module,
            comment: "VoiceOver: a break in a chart's line that lasts until now. The argument is a formatted time."
        )
    }

    /// VoiceOver: a break shorter than a minute, or one whose two times read the same across a change of clock, said
    /// with its length: "No readings for 12 seconds at 6:51 PM."
    static func noReadings(for duration: String, at moment: String) -> String {
        String(
            localized: "No readings for \(duration) at \(moment).",
            bundle: .module,
            comment: "VoiceOver: a short break in a chart's line. The arguments are a formatted length and time."
        )
    }

    /// VoiceOver: how many breaks come before the ones read with their times: "2 earlier breaks."
    static func earlierBreaks(_ count: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "\(count) earlier break.",
                bundle: .module,
                comment: "VoiceOver: one more break in a chart's line before the ones read out. Formatted count."
            )
            : String(
                localized: "\(count) earlier breaks.",
                bundle: .module,
                comment: "VoiceOver: more breaks in a chart's line before the ones read out. Formatted count."
            )
    }

    /// A time with its day when that is not today: "1:10 AM", "yesterday at 11:10 PM", "Dec 3 at 1:10 AM" (copy guide
    /// §7, in a sentence).
    static func moment(_ date: Date, now: Date, formatter: SightFormatter) -> String {
        let time = formatter.clockTime(date)
        guard !formatter.calendar.isDate(date, inSameDayAs: now) else { return time }
        let day = formatter.day(date, now: now, context: .middleOfSentence)
        return String(
            localized: "\(day) at \(time)",
            bundle: .module,
            comment: "A day and a time inside a sentence: 'yesterday at 11:10 PM'. The arguments are formatted."
        )
    }
}
