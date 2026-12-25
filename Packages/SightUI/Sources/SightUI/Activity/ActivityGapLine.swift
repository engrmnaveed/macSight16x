// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A stretch in which Sight could not see connections, as a line of the timeline (views.md §13.8): "Sight wasn't
/// running from 3:25 AM to 7:41 AM.". Without it the timeline is silent there, which reads as "nothing happened".
///
/// Its words are the view's own (`ActivityText`), with the gap's two clock times, and name nothing observed. They say
/// why Sight could not see only where that is known. A gap that starts on an earlier day than it ends says that day,
/// as a chart's note does (`ChartText.moment`): "Sight wasn't running from yesterday at 6:00 PM to 9:00 AM.", where the
/// line's group names the end's day. A gap whose two times would read the same, as one within a minute does, says how
/// long it was instead: "Sight wasn't looking for 35 seconds at 8:12 PM.".
///
/// The words are made once, when the line is made: it is isolated to no actor, so `SightPresentation` makes it off the
/// main actor with the timeline's other lines, and makes it again when the day or the formatter's time zone or calendar
/// changes. The line is placed, and shows its time, at the gap's end, when Sight could see again.
public struct ActivityGapLine: Sendable, Hashable, Identifiable {
    /// What tells a gap's line from another's: the gap's two times, and its reason.
    public struct Identity: Sendable, Hashable {
        let from: Date
        let to: Date
        let reason: Observed<GapReason>
    }

    /// The line's identity.
    public let id: Identity

    /// The line's sentence.
    public let text: String

    /// When Sight stopped seeing connections.
    public var from: Date {
        id.from
    }

    /// When it could see them again.
    public var to: Date {
        id.to
    }

    /// Why it could not, which may not be known.
    public var reason: Observed<GapReason> {
        id.reason
    }

    /// The time the line shows and is placed by: the gap's end.
    public var time: Date {
        to
    }

    /// Makes the line of a gap in the connection stream, read at `now`, worded with the formatter's clock times and,
    /// for a start on an earlier day than the end, the start's day as seen from `now`. The gap ends no earlier than it
    /// starts, as every gap does (`ObservationGap`).
    public init(from: Date, to: Date, reason: Observed<GapReason>, now: Date, formatter: SightFormatter) {
        id = Identity(from: from, to: to, reason: reason)
        let start = formatter.calendar.isDate(from, inSameDayAs: to)
            ? formatter.clockTime(from)
            : ChartText.moment(from, now: now, formatter: formatter)
        let end = formatter.clockTime(to)
        guard start == end else {
            text = ActivityText.gap(reason, from: start, to: end)
            return
        }
        // To the nearest second, and never "0 seconds".
        let length = Duration.seconds(max(1, to.timeIntervalSince(from).rounded()))
        text = ActivityText.gap(reason, lasting: formatter.duration(length), at: end)
    }
}
