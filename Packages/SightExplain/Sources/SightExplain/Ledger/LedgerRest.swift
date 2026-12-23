// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The places a day reached past the most it lists (`DestinationLedger.Limits.places`), added up for one account: how
/// many there were, and everything their connections carried and were decided, so that nothing past the limit is lost
/// without a word. A stop or a hold among them is still counted here.
///
/// It names none of them. Another account's are added up apart, since nothing is to follow from its connections
/// (`../decisions.md` #62 a).
public struct LedgerRest: Sendable, Equatable {
    /// Whose account made the connections.
    public let account: Subject.Account

    /// How many places there were.
    public let places: LedgerPlaceCount

    /// How many connections went to them.
    public let connections: Int

    /// How many of those are open as far as the providers know.
    public let openConnections: Int

    /// How much they carried in the day.
    public let bytes: LedgerBytes

    /// What the policy decided for them.
    public let decisions: LedgerDecisions

    /// How many were an actor's first contact that the policy noted, as `LedgerFirstContact.noted`.
    public let noted: Int

    /// Makes the rest of a day, or refuses parts that contradict each other.
    public init(
        account: Subject.Account,
        places: LedgerPlaceCount,
        connections: Int,
        openConnections: Int,
        bytes: LedgerBytes,
        decisions: LedgerDecisions,
        noted: Int
    ) throws(LedgerRefusal) {
        self.init(
            unchecked: account,
            places: places,
            connections: connections,
            openConnections: openConnections,
            bytes: bytes,
            decisions: decisions,
            noted: noted
        )
        try check()
    }

    /// Makes a rest of parts that are known to agree: the ledger's own, which its tests make again through `init`.
    init(
        unchecked account: Subject.Account,
        places: LedgerPlaceCount,
        connections: Int,
        openConnections: Int,
        bytes: LedgerBytes,
        decisions: LedgerDecisions,
        noted: Int
    ) {
        self.account = account
        self.places = places
        self.connections = connections
        self.openConnections = openConnections
        self.bytes = bytes
        self.decisions = decisions
        self.noted = noted
    }

    private func check() throws(LedgerRefusal) {
        guard connections > 0 else { throw .noConnection }
        guard places.number > 0 else { throw .countNotPositive }
        guard places.number <= connections else { throw .countsDisagree }
        try LedgerEntry.checkPart(openConnections, of: connections)
        try LedgerEntry.checkAmounts(bytes)
        try LedgerEntry.checkDecisions(decisions, connections: connections, openConnections: openConnections)
        try LedgerEntry.checkPart(noted, of: decisions.noted)
    }
}

/// A count of places: all of them, or the least there may be.
public enum LedgerPlaceCount: Sendable, Hashable {
    /// Every place.
    case exact(Int)

    /// More than are told apart (`DestinationLedger.Limits.countedPlaces`).
    case atLeast(Int)

    /// The number, whichever it is.
    public var number: Int {
        switch self {
        case let .exact(number), let .atLeast(number): number
        }
    }
}

/// The places past the most a day lists, as they are added up in any order.
struct LedgerRestTally: Sendable {
    /// The most places told apart.
    private let limit: Int
    /// One number for each place, made from its bytes with a key of this process's own: enough to tell two places
    /// apart, and never what they are. Two places share one about once in 2^64.
    private var places: Set<Int> = []
    private var hasMore = false
    private var connections = 0
    private var openConnections = 0
    private var sent = LedgerAmountTally()
    private var received = LedgerAmountTally()
    private var decisions = LedgerDecisionTally()
    private var noted = 0

    init(limit: Int) {
        self.limit = limit
    }

    /// Adds what a day says of a place it does not list.
    mutating func add(_ tally: LedgerTally, of place: LedgerPlace) {
        let mark = place.hashValue
        if places.count < limit {
            places.insert(mark)
        } else if !places.contains(mark) {
            hasMore = true
        }
        connections += tally.connections
        openConnections += tally.openConnections
        sent.merge(tally.sent)
        received.merge(tally.received)
        decisions.merge(tally.decisions)
        noted += tally.kept?.noted ?? 0
    }

    /// The rest, with `allLeast` as `LedgerTally.entry(account:allLeast:)` takes it.
    func value(account: Subject.Account, allLeast: Bool) -> LedgerRest {
        LedgerRest(
            unchecked: account,
            places: hasMore ? .atLeast(places.count) : .exact(places.count),
            connections: connections,
            openConnections: openConnections,
            bytes: LedgerBytes(sent: sent.value(allLeast: allLeast), received: received.value(allLeast: allLeast)),
            decisions: LedgerDecisions(decisions),
            noted: noted
        )
    }
}

extension LedgerRest: PlaceholderPrinting {
    /// A fixed placeholder.
    public static let placeholder = "<ledger rest>"
}
