// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A stretch in which Sight could not see connections, as a line of the timeline (views.md §13.8): "Sight wasn't
/// running from 3:25 AM to 7:41 AM.". Without it the timeline is silent there, which reads as "nothing happened".
///
/// Its words are the view's own (`ActivityText`), with the gap's two clock times, and name nothing observed. A gap that
/// starts on an earlier day than it ends says that day, as a chart's note does (`ChartText.moment`): "Sight wasn't
/// running from yesterday at 6:00 PM to 9:00 AM.", where the line's group names the end's day. They are made once,
/// when the line is made: it is isolated to no actor, so `SightPresentation` makes it off the main actor with the
/// timeline's other lines, and makes it again when the day or the formatter's time zone or calendar changes. The line
/// is placed, and shows its time, at the gap's end, when Sight could see again.
public struct ActivityGapLine: Sendable, Hashable, Identifiable {
    /// The gap.
    public let gap: ObservationGap

    /// The line's sentence.
    public let text: String

    /// The line's identity: its gap.
    public var id: ObservationGap {
        gap
    }

    /// The time the line shows and is placed by: the gap's end.
    public var time: Date {
        gap.to
    }

    /// Makes the line of a gap in the connection stream, read at `now`, worded with the formatter's clock times and,
    /// for a start on an earlier day than the end, the start's day as seen from `now`.
    public init(_ gap: ObservationGap, now: Date, formatter: SightFormatter) {
        self.gap = gap
        let start = formatter.calendar.isDate(gap.from, inSameDayAs: gap.to)
            ? formatter.clockTime(gap.from)
            : ChartText.moment(gap.from, now: now, formatter: formatter)
        text = ActivityText.gap(gap.reason, from: start, to: formatter.clockTime(gap.to))
    }
}
