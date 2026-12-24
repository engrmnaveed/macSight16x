// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Where the connections of one actor go that are open now and that the policy lets through
/// (`FollowedConnection.isLetThrough`), of which there is at least one.
///
/// It is of the moment the connections were read to, so a page asks `ActorsToday`, which says when that is now.
struct OpenPlaces: Equatable {
    /// Where the one goes that was active last, and of two active at one moment the one whose latest record was read
    /// last. Of connections that Sight only looks at it is the one found last.
    let latest: Destination

    /// What all of them add up to.
    let sum: ConnectionSum

    /// The places while the day's connections are read, one open connection after the other.
    struct Tally {
        private var latest: FollowedConnection?
        private var sum: ConnectionSum

        /// Begins with `none`, the sum of no connection, which says whether the day's sources have names.
        init(from none: ConnectionSum) {
            sum = none
        }

        /// Takes in a connection that is open now and let through.
        mutating func add(_ connection: FollowedConnection) {
            if latest.map(connection.wasActive(after:)) ?? true {
                latest = connection
            }
            sum.add(connection)
        }

        /// The places, or `nil` with no such connection.
        var places: OpenPlaces? {
            latest.map { OpenPlaces(latest: $0.record.destination, sum: sum) }
        }
    }
}

extension OpenPlaces {
    /// Where they go, for a day on which connections are only looked at: "Connected to …" (`LookedRunKey`).
    ///
    /// One place is said in the timeline's own words for it. Several are counted as the Agents list counts them ("3
    /// addresses", "1 service and 2 addresses"), since nothing tells which of them it is at work with. The count is of
    /// one look, and a look sees all that is open then, so it says "at least" only where a place besides is not kept.
    func phrase(_ context: SentenceContext) -> String {
        guard sum.places > 1 || (sum.places == 1 && sum.notKept > 0) else { return latest.sentencePhrase(context) }
        let totals = ServiceTotals(sum.ofOneLook, isSession: true)
        return Sentence.placesPart(totals, withNew: false, leading: false, context.formatter)
            ?? latest.sentencePhrase(context)
    }
}
