// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One program of a day with everything it was connected to off this Mac (`LedgerByProgram`): a user of the day's
/// places, told from another as a place tells its users apart (`LedgerUsers`), so that a program left over from a
/// session is never counted as its agent.
public struct LedgerProgram: Sendable, Equatable {
    /// Which program it is. It holds an identifier alone, and is never drawn, spoken or logged.
    public struct Key: Sendable, Hashable {
        let bytes: [UInt8]

        init(_ subject: Subject) {
            bytes = subject.ledgerOrderBytes
        }
    }

    /// One place it reached.
    struct Place: Sendable, Equatable {
        let destination: Destination
        /// When it was first and last seen there, and whether a connection is open now (`LedgerUser`).
        let firstSeen: Date
        let lastSeen: Date
        let isOpenNow: Bool
        /// Orders places that nothing else tells apart, the same way every time.
        let order: LedgerOrder
    }

    /// Which program it is.
    public let key: Key

    /// The program, with the weakest basis any of its connections gave, and how many connections it made off this Mac,
    /// when they were first and last seen, and whether one is open now.
    public let user: LedgerUser

    /// The places it reached that are kept: those with a connection open now first, each where it was first seen
    /// latest, then the rest, the one last seen latest first. None where it is a browser, as any of its connections may
    /// say. An agent with a session Sight treats as one has the places of its other sessions.
    let places: [Place]

    /// Whether it may have reached places that are not here: the day names no more than so many programs a place, and
    /// lists no more than so many places.
    let mayHaveMorePlaces: Bool

    /// How many of its connections had no place kept, by reason.
    /// A browser or a session Sight treats as one.
    let ofBrowser: Int

    /// The system program that connects for web pages.
    let ofWebView: Int

    /// A program Sight could not tell from a browser in time.
    let notKept: Int

    /// Why it has the mark "Agent inside", or `nil` where it has none.
    let inside: AgentsInside.Mark?

    /// How many places it reached, or at least reached where `mayHaveMorePlaces`.
    public var placeCount: Int {
        places.count
    }

    /// Whether it shows however many programs there are: an agent or a bot, one that may be an agent until the person
    /// says what it is, and an app with an agent inside.
    var isNeverFolded: Bool {
        rank < Self.rankOfTheRest
    }

    /// Where it stands among the programs: an agent and a bot, one that may be an agent, an app with an agent inside,
    /// then every other.
    private var rank: Int {
        switch user.subject.kind {
        case .agent, .bot: 0
        case .possibleAgent: 1
        case .app, .program, .system, .notKnown: inside == nil ? Self.rankOfTheRest : 2
        }
    }

    private static let rankOfTheRest = 3

    /// Whether it is listed before another: by its rank, then the one that reached the most places, then the one first
    /// seen earliest. So the list keeps its order while what is open now comes and goes.
    func comesBefore(_ other: LedgerProgram) -> Bool {
        guard rank == other.rank else { return rank < other.rank }
        guard places.count == other.places.count else { return places.count > other.places.count }
        guard user.firstSeen == other.user.firstSeen else { return user.firstSeen < other.user.firstSeen }
        return key.bytes.lexicographicallyPrecedes(other.key.bytes)
    }
}

extension LedgerProgram.Place {
    init(_ entry: LedgerEntry, reachedBy user: LedgerUser) {
        destination = entry.destination
        firstSeen = user.firstSeen
        lastSeen = user.lastSeen
        isOpenNow = user.isOpenNow
        order = LedgerOrder(entry.place)
    }

    /// Whether the place is listed before another of the same program.
    func comesBefore(_ other: Self) -> Bool {
        guard isOpenNow == other.isOpenNow else { return isOpenNow }
        let (mine, theirs) = isOpenNow ? (firstSeen, other.firstSeen) : (lastSeen, other.lastSeen)
        guard mine == theirs else { return mine > theirs }
        return order < other.order
    }
}

extension LedgerUser {
    /// One user of several places as one, given in the order it was first seen at them: every connection, the first
    /// and the last sighting, and the weakest basis of any, named as the first of those with the weakest rule.
    init?(ofPlaces users: [LedgerUser]) {
        guard let first = users.first else { return nil }
        var subject = BurstSubject(first.subject)
        for user in users.dropFirst() {
            subject.note(user.subject)
        }
        self.init(
            subject: subject.value,
            connections: users.reduce(0) { $0 + $1.connections },
            firstSeen: users.reduce(first.firstSeen) { min($0, $1.firstSeen) },
            lastSeen: users.reduce(first.lastSeen) { max($0, $1.lastSeen) },
            isOpenNow: users.contains(where: \.isOpenNow)
        )
    }
}

extension LedgerProgram: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger program>"
}

extension LedgerProgram.Key: PlaceholderPrinting {
    /// A fixed placeholder.
    public static let placeholder = "<ledger program key>"
}

extension LedgerProgram.Place: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    static let placeholder = "<ledger program place>"
}
