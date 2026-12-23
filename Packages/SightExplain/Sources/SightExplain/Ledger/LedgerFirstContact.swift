// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Whether a place was contacted for the first time today, as far as Sight has seen
/// (`ConnectionActivity.FirstContact`).
///
/// Only a connection first seen in the day can be a first contact of the day: one that was open before the day began
/// shows that the place was contacted before it, whatever its record says.
public struct LedgerFirstContact: Sendable, Hashable {
    /// Whether an actor contacted the place for the first time, and when.
    public let forActor: LedgerContact

    /// Whether this Mac did: no program on it that Sight keeps destinations for had contacted the place before. It can
    /// be a first contact where the actor's is not known: Sight may hold no history of that actor.
    public let forMac: LedgerContact

    /// How many of the connections that were an actor's first contact the policy noted: what "New" may be said of. A
    /// note on any other connection is no more than "Noted".
    public let noted: Int

    /// Makes the first contacts of an entry. `LedgerEntry.init` checks them against the rest of the entry.
    public init(forActor: LedgerContact, forMac: LedgerContact, noted: Int) {
        self.forActor = forActor
        self.forMac = forMac
        self.noted = noted
    }
}

/// Whether any of an entry's connections was a first contact.
public enum LedgerContact: Sendable, Hashable {
    /// At least one was. The time is the first sighting of the earliest that was, which can come after the entry's own:
    /// a service one agent has used all day is new for another at noon.
    case first(Date)

    /// None was: every connection is known not to be one.
    case seenBefore

    /// None is known to be one, and Sight does not know for at least one of them.
    case notKnown(UnknownReason)
}

/// First contacts as they are added up, in any order.
struct LedgerContactTally: Sendable {
    private(set) var earliest: Date?
    private(set) var unknown = BurstTally.Unknown()

    /// Counts the answer of one connection, first seen at `time`.
    mutating func count(_ answer: Observed<Bool>, at time: Date) {
        switch answer {
        case .known(true): earliest = min(earliest ?? time, time)
        case .known(false): break
        case let .unknown(reason): unknown.count(reason, 1)
        }
    }

    var value: LedgerContact {
        if let earliest {
            .first(earliest)
        } else if let reason = unknown.reason {
            .notKnown(reason)
        } else {
            .seenBefore
        }
    }
}
