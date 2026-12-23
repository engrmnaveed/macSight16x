// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

extension ConnectionActivity {
    /// The latest moment the record knows the connection to have been open: its end where that was seen, and its last
    /// sighting otherwise.
    ///
    /// **The rule for which day a connection is in**, which the day's ledger (`DestinationLedger`) and the Agents
    /// list's totals (`ActorsToday`) both ask here: one that is over is in the day only if it was last known to be
    /// open in the day, by any of its records. One still open is in it. An end that was not seen is only when the
    /// connection was found gone, which after a night without Sight is hours after it was over, so it puts nothing in
    /// the day.
    ///
    /// Where the end was not seen this is only as right as `lastSeen`, which says what a source gives there.
    var lastKnownOpen: Date {
        end?.isExact == true ? latestActivity : lastSeen
    }
}
