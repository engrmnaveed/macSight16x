// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

extension ActivityFeed {
    /// Activity's newest lines of today at a moment, for the Now page, or `nil` with no source: worded where this
    /// page's own are, so that a day is grouped and worded once for both and neither says what the other does not.
    /// `agents` is the agents' day of the same moment, by which a session treated as a browser has no place in a line.
    ///
    /// It is the one place where the Now page asks for them, and it changes nothing else of what Activity shows.
    nonisolated func newestLines(
        through moment: Date, lastLook: Date?, agents: ActorsLedger
    ) async -> NowActivity? {
        await wording?.forNow(through: moment, lastLook: lastLook, agents: agents)
    }

    /// The Now page went out of sight: what was kept for its lines alone is let go of.
    nonisolated func letGoOfNewestLines() async {
        await wording?.letGoOfNewer()
    }
}
