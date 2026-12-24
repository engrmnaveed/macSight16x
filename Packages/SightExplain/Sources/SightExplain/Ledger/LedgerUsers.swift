// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Who reached a place: the actors, in the order they were first seen there, each with how many connections it made.
///
/// An actor is one user, however many sessions it had, but for connections made by a program that outlived its session
/// or whose session's root Sight cannot see running: those are a user of their own, since a sentence never says that
/// the agent made them (`Subject.Basis.sessionRootRunning`). Past `DestinationLedger.Limits.users`, the users listed
/// are the first by identifier, whatever order they came in, and the connections of the rest are counted. Nobody is
/// listed for another account's connections: they are all counted in `leftOut`.
public struct LedgerUsers: Sendable, Equatable {
    /// The users listed, in the order they were first seen.
    public let named: [LedgerUser]

    /// Connections by a user that is not listed: a count of connections, not of users.
    public let leftOut: Int

    /// Makes the users of an entry. `LedgerEntry.init` checks them against the rest of the entry.
    public init(named: [LedgerUser], leftOut: Int) {
        self.named = named
        self.leftOut = leftOut
    }
}

/// One user of a place.
public struct LedgerUser: Sendable, Equatable {
    /// The actor, with the weakest basis any of its connections gave, part by part, named as the first of those with
    /// the weakest rule named it, as a line of the timeline names its subject. Its session is that connection's: with
    /// a ledger of the whole day, one of the sessions the actor had, never a sign that it had one alone.
    public let subject: Subject

    /// How many of the entry's connections it made.
    public let connections: Int

    /// When one of them was first seen, no earlier than the day's start.
    public let firstSeen: Date

    /// The latest moment one of them was known to be open, no earlier than the day's start. One that was only found
    /// gone was last seen when it was last seen open, as everywhere (`ConnectionActivity.lastKnownOpen`).
    public let lastSeen: Date

    /// Whether one of them is open now, by the rule the Agents list has for "online now" (`OpenNow`).
    public let isOpenNow: Bool

    /// Makes a user. `LedgerEntry.init` checks it against the rest of the entry.
    public init(subject: Subject, connections: Int, firstSeen: Date, lastSeen: Date, isOpenNow: Bool) {
        self.subject = subject
        self.connections = connections
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.isOpenNow = isOpenNow
    }
}

extension Subject {
    /// What tells one user of a place from another, in the order that decides which are listed: the actor, then
    /// whether it is the actor's own doing (`standing`).
    var ledgerOrderBytes: [UInt8] {
        withUnsafeBytes(of: id.rawValue.uuid) { Array($0) } + [standing]
    }

    /// Whether a sentence may say that the actor itself did it: its session's root is running, or it has no session
    /// (0); Sight cannot see that (1); or the program outlived its session (2).
    var standing: UInt8 {
        switch basis.sessionRootRunning {
        case nil, .known(true): 0
        case .unknown: 1
        case .known(false): 2
        }
    }
}

extension LedgerUsers: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<ledger users>"
}

extension LedgerUser: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<ledger user>"
}
