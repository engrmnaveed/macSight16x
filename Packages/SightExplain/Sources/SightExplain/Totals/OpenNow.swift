// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The one rule for whether a connection that nobody said has ended is open now, by the reading the timeline's "is
/// talking to" has (`Burst.isTalking(at:)`). The Agents list asks it for "online now" (`ActorsToday`) and the day's
/// ledger for who is at a place now (`LedgerUser.isOpenNow`), so of the same records, read as far, both say the same.
///
/// It is an answer as of how far the stream was read, and not of this moment. What a page says of it once the stream is
/// read less far than now is the page's own (`CoveredTime.isBehind(readThrough:at:)`): Network then gives a time where
/// it said "Now", and the Agents list goes on counting who was online at the last moment read.
///
/// It is open now if it was seen since the latest gap in the connection stream, and within its provider's interval and
/// the allowance of how far that stream was read. One from a provider that tells of every change is open until it says
/// otherwise, but for what a gap hides.
struct OpenNow {
    /// The moment through which the connection stream was read, or why it was not.
    let readThrough: Observed<Date>

    /// When the latest gap in the connection stream began, or `nil` when there was none.
    let latestGapStart: Date?

    /// How much later than its next look a connection's provider may be before it counts as gone.
    let allowance: Duration

    /// Whether a connection with no end, last seen then by a provider that looks at this interval, is open now.
    func holds(lastSeen: Date, interval: Duration?) -> Bool {
        if let latestGapStart, lastSeen <= latestGapStart {
            return false
        }
        guard let interval else { return true }
        guard case let .known(through) = readThrough else { return false }
        return through <= lastSeen.adding(interval).adding(allowance)
    }
}
