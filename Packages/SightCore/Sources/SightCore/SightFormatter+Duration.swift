// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A length of time in its largest unit: "12 seconds", "50 min", "2 h 5 min", "19 days".
    ///
    /// Whole units only, never rounded up, so 59.9 minutes reads "59 min". Hours carry their
    /// minutes; days stand alone. A negative duration gives the placeholder.
    func duration(_ duration: Duration) -> String {
        guard duration >= .zero else { return Self.placeholder }
        let seconds = duration.components.seconds
        if seconds < 60 {
            return seconds == 1 ? "1 second" : "\(integer(seconds)) seconds"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return "\(integer(minutes)) min"
        }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "\(integer(hours)) h" : "\(integer(hours)) h \(integer(rest)) min"
        }
        let days = hours / 24
        return days == 1 ? "1 day" : "\(integer(days)) days"
    }

    /// Time left on a countdown, as a clock: "0:24", "10:00", "1:01:01".
    ///
    /// A part second counts as a whole one, so the countdown reads "0:00" only when time is up.
    /// Time already past reads "0:00".
    func countdown(_ remaining: Duration) -> String {
        var seconds: Int64 = 0
        if remaining > .zero {
            let components = remaining.components
            seconds = components.seconds
            if components.attoseconds > 0, seconds < Int64.max {
                seconds += 1
            }
        }
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let rest = seconds % 60
        let plain = IntegerFormatStyle<Int64>(locale: locale).grouping(.never)
        let padded = plain.precision(.integerLength(2))
        if hours > 0 {
            return "\(plain.format(hours)):\(padded.format(minutes)):\(padded.format(rest))"
        }
        return "\(plain.format(minutes)):\(padded.format(rest))"
    }
}
