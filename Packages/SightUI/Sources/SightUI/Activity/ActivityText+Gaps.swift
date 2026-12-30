// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words for a stretch in which Sight could not see connections (views.md §13.8), each a proposal. Each says only
/// what is known: that connections could have happened then, not that any did.
extension ActivityText {
    /// With its two clock times: "Sight wasn't running from 3:25 AM to 7:41 AM." while Sight was not running; "Network
    /// visibility was off from … to …." while the person had it off; for every other cause that is known (a provider
    /// that fell behind, a source that failed, the timeline itself falling behind) "Sight may have missed connections
    /// from … to …."; and "Sight wasn't looking from … to …." while it ran and had not begun to look, and where the
    /// cause is not known, since that claims none. A time at one of Sight's two limits would read as the third, and has
    /// no line here: the page says it over them (`TimelineSummary`).
    static func gap(_ reason: Observed<GapReason>, from start: String, to end: String) -> String {
        switch reason {
        case .unknown, .known(.notLooking):
            String(
                localized: "Sight wasn't looking from \(start) to \(end).",
                bundle: .module,
                comment: "Line for a stretch before Sight looked, or unseen for a reason not known. Two clock times."
            )
        case .known(.notRunning):
            String(
                localized: "Sight wasn't running from \(start) to \(end).",
                bundle: .module,
                comment: "Activity line for a stretch in which Sight was not running. The arguments are clock times."
            )
        case .known(.switchedOff):
            String(
                localized: "Network visibility was off from \(start) to \(end).",
                bundle: .module,
                comment: "Activity line for a stretch with network visibility off. The arguments are clock times."
            )
        case .known(.fellBehind), .known(.sourceFailed), .known(.subscriberFellBehind), .known(.watchLimited),
             .known(.lookLimited):
            String(
                localized: "Sight may have missed connections from \(start) to \(end).",
                bundle: .module,
                comment: "Activity line for a stretch Sight could not keep up with. The arguments are clock times."
            )
        }
    }

    /// Where the two clock times would read the same, as within one minute: how long it was, and when. "Sight wasn't
    /// looking for 35 seconds at 8:12 PM."
    static func gap(_ reason: Observed<GapReason>, lasting length: String, at time: String) -> String {
        switch reason {
        case .unknown, .known(.notLooking):
            String(
                localized: "Sight wasn't looking for \(length) at \(time).",
                bundle: .module,
                comment: "As the line for a stretch before Sight looked, within one minute. A length and a clock time."
            )
        case .known(.notRunning):
            String(
                localized: "Sight wasn't running for \(length) at \(time).",
                bundle: .module,
                comment: "Activity line for a stretch without Sight, within one minute. A length and a clock time."
            )
        case .known(.switchedOff):
            String(
                localized: "Network visibility was off for \(length) at \(time).",
                bundle: .module,
                comment: "Activity line for a stretch with it off, within one minute. A length and a clock time."
            )
        case .known(.fellBehind), .known(.sourceFailed), .known(.subscriberFellBehind), .known(.watchLimited),
             .known(.lookLimited):
            String(
                localized: "Sight may have missed connections for \(length) at \(time).",
                bundle: .module,
                comment: "Line for a stretch Sight couldn't keep up with, within one minute. A length and a clock time."
            )
        }
    }
}
