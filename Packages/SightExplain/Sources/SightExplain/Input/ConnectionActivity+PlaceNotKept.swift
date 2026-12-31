// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

extension ConnectionActivity {
    /// The same connection with nothing of where it went: no destination, no far end, and no first contact, which would
    /// say that the place was new. Whose it is, when it was, what it carried and what was decided stay.
    var placeNotKept: ConnectionActivity {
        ConnectionActivity(hidingPlaceOf: self)
    }

    /// It copies the parts one by one, and refuses nothing: a connection whose destination is not kept agrees with any
    /// other part.
    init(hidingPlaceOf other: ConnectionActivity, as destination: Destination = .notKept) {
        id = other.id
        subject = other.subject
        tool = other.tool
        self.destination = destination
        remote = .unknown(.notReported)
        direction = other.direction
        bytes = other.bytes
        firstSeen = other.firstSeen
        firstSeenIsStart = other.firstSeenIsStart
        lastSeen = other.lastSeen
        end = other.end
        firstContact = .notKnown
        verdict = other.verdict
        reason = other.reason
        hold = other.hold
        coverage = other.coverage
        interval = other.interval
    }
}

extension BurstGrouper.Input {
    /// The same input, a connection's with nothing of where it went.
    var placeNotKept: BurstGrouper.Input {
        guard case let .connection(record) = self else { return self }
        return .connection(record.placeNotKept)
    }
}
