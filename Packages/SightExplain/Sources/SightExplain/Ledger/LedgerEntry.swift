// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// One place the day's connections went, and everything the day's ledger says of it: who reached it, how much moved,
/// when, and what the policy decided.
///
/// **It is the one roll-up of connections by destination in the product.** `DestinationLedger` makes it from the
/// inputs the timeline reads; the store's own roll-up (M2-07) is to make it through `init`, which refuses parts that
/// contradict each other (`LedgerRefusal`). So a view of the day and a view of a session read one type, whichever made
/// it.
///
/// **What is not kept is not here** (`../decisions.md` #98). The entry of the connections whose destination is not kept
/// has their users, their count, their amounts, their times and what was decided, and `kept` is `nil`: no host, no
/// address, no port, no count of hosts and no first contact, so no sentence and no count made from an entry can say
/// where a browser connected, or that it was somewhere new. There are two such entries of the person's account: one of
/// the programs Sight knows to be browsers, with the sessions it treats as one (`Destination.isOfBrowser`), and one of
/// those that could not be told from one in time (`Destination.notKept`), of which nothing may name a browser.
///
/// **Another account's** (`account`, `../decisions.md` #62 a): its address alone, no site name and no user. It is an
/// entry of its own whatever the person's own programs reached, and nothing is to follow from it: it is never counted
/// as stopped in a summary and never alerted on.
///
/// **Exact, or at least.** Its connections and its amounts are totals over the time the ledger covers, so where Sight
/// may have missed some of that time they are the least there may have been. That is so when a gap in which something
/// may have been missed lies in it (`StreamGap.mayHaveMissed`), wherever the place's own connections fall, since Sight
/// cannot say that the place was not reached while nobody watched; and when a provider that only looks at intervals
/// told of one of the connections, or of whose it was. It is the rule every total in the product follows.
public struct LedgerEntry: Sendable, Equatable {
    /// Where the connections went: the destination's naming, category and owner, as its first connection gives them,
    /// and neither of the last two for what is not kept.
    /// It holds no name a program only claimed, and no one host for a service (its naming's host is not known here,
    /// since its connections can be named by several): `Kept.hosts` lists them. An address is `notReported` when a
    /// provider that covers names gave none for any connection, and `notCovered` only when names were covered for none.
    public let destination: Destination

    /// Whose account made the connections.
    public let account: Subject.Account

    /// Who made them.
    public let users: LedgerUsers

    /// How many there were. A connection is counted once, however many records it had, in the place its latest record
    /// says it went to. The counts of its parts below are of the same connections, so they are the least there may have
    /// been wherever this is.
    public let connections: LedgerCounted

    /// How many of them are open as far as the providers know. Their amounts are those last reported.
    public let openConnections: Int

    /// How much they carried in the day.
    public let bytes: LedgerBytes

    /// When one of them was first seen in the day: the day's start for one that was open when the day began.
    public let firstSeen: Date

    /// The latest moment any of their records reported, no earlier than `firstSeen`.
    public let lastActivity: Date

    /// How many are not known to have been opened by a process on this Mac, by any record of each. An entry with any
    /// such connection never says that something reached out to the place.
    public let notKnownOutbound: Int

    /// What the policy decided for them.
    public let decisions: LedgerDecisions

    /// What is held only of a place that is kept, or `nil` for the entry of what is not.
    public let kept: Kept?

    /// What the ledger holds of a place that is kept, and of no other.
    public struct Kept: Sendable, Equatable {
        /// The hosts the connections were named by, and the addresses and ports they went to.
        public let hosts: LedgerHosts

        /// Whether any was a first contact.
        public let firstContact: LedgerFirstContact

        /// Makes what is held of a place that is kept. `LedgerEntry.init` checks it against the rest of the entry.
        public init(hosts: LedgerHosts, firstContact: LedgerFirstContact) {
            self.hosts = hosts
            self.firstContact = firstContact
        }
    }

    /// Which entry it is: where the connections went, and whose account made them.
    public var place: LedgerPlace {
        LedgerPlace(destination, account: account)
    }

    /// Makes an entry, or refuses parts that contradict each other or say more than an entry may hold.
    public init(
        destination: Destination,
        account: Subject.Account,
        users: LedgerUsers,
        connections: LedgerCounted,
        openConnections: Int,
        bytes: LedgerBytes,
        firstSeen: Date,
        lastActivity: Date,
        notKnownOutbound: Int,
        decisions: LedgerDecisions,
        kept: Kept?
    ) throws(LedgerRefusal) {
        self.init(
            unchecked: destination,
            account: account,
            users: users,
            connections: connections,
            openConnections: openConnections,
            bytes: bytes,
            firstSeen: firstSeen,
            lastActivity: lastActivity,
            notKnownOutbound: notKnownOutbound,
            decisions: decisions,
            kept: kept
        )
        try check()
    }

    /// Makes an entry of parts that are known to agree: the ledger's own, which its tests make again through `init`.
    init(
        unchecked destination: Destination,
        account: Subject.Account,
        users: LedgerUsers,
        connections: LedgerCounted,
        openConnections: Int,
        bytes: LedgerBytes,
        firstSeen: Date,
        lastActivity: Date,
        notKnownOutbound: Int,
        decisions: LedgerDecisions,
        kept: Kept?
    ) {
        self.destination = destination
        self.account = account
        self.users = users
        self.connections = connections
        self.openConnections = openConnections
        self.bytes = bytes
        self.firstSeen = firstSeen
        self.lastActivity = lastActivity
        self.notKnownOutbound = notKnownOutbound
        self.decisions = decisions
        self.kept = kept
    }
}

extension LedgerEntry: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger entry>"
}

extension LedgerEntry.Kept: PlaceholderPrinting {
    /// A fixed placeholder. The hosts and the addresses are never printed.
    public static let placeholder = "<ledger entry's kept facts>"
}
