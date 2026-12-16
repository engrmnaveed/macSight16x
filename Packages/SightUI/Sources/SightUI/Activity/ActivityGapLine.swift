// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A stretch in which Sight could not see connections, as a line of the timeline (views.md §13.8): "Sight wasn't
/// running from 3:25 AM to 7:41 AM.". Without it the timeline is silent there, which reads as "nothing happened".
///
/// Its words are the view's own (`ActivityText`), with the gap's two clock times, and name nothing observed. They are
/// made once, when the line is made: it is isolated to no actor, so `SightPresentation` makes it off the main actor
/// with the timeline's other lines. The line is placed, and shows its time, at the gap's end, when Sight could see
/// again.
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

    /// Makes the line of a gap in the connection stream, worded with the formatter's clock times.
    public init(_ gap: ObservationGap, formatter: SightFormatter) {
        self.gap = gap
        text = ActivityText.gap(
            gap.reason,
            from: formatter.clockTime(gap.from),
            to: formatter.clockTime(gap.to)
        )
    }
}
