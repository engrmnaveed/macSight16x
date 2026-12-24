// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// One place a session talked to, in words (B7's "Talked to"): its category, what it is called, what the policy did
/// and one amount.
///
/// It is made from an entry of the session's own ledger (`LedgerScope.session`), and says of the place what the
/// destinations card says of it (`DestinationRow`): the same name with the same span, and the same status by the same
/// rule. What differs is what goes with the name, since the page has one line where the card has two:
///
/// - **A recognized service** is its name alone: its owner is the card's.
/// - **A host or an address with no service** is itself alone. Its group says "Unrecognized", or "Not named yet" where
///   its own source gives no names (`SessionGroup`); on a day no source has names the page has no groups and says so
///   once. Beside an address of a local network stands what the address alone says: "on a private network".
/// - **This Mac** is followed by what the card has: the name of what listens there, or "this Mac only".
/// - **A place not kept** reads "Not kept" and says how many connections went where Sight does not know: "Sight
///   couldn't keep where 3 connections went." It is a row like any other, and no service (`SessionSummary`).
///
/// **No row names a browser.** Inside a session a connection is the agent's, whichever program made it. One whose maker
/// was found late can come from a program on the list of browsers, and is read as any other whose place is not kept
/// (`ConnectionActivity`). So a session has at most one such place, in the group "Not kept".
public struct SessionPlaceRow: Sendable, Equatable {
    /// Which place it is. It holds a host or an address, so it is never drawn, spoken or logged.
    public let place: LedgerPlace

    /// The group it is in: never "Browsers".
    public let group: SessionGroup

    /// What it is called: a service, a host, an address, "This Mac" or "Not kept".
    public let title: DestinationRow.Line

    /// What goes with the name, or `nil`.
    public let detail: DestinationRow.Line?

    /// What the policy did.
    public let status: VerdictWord

    /// How much data moved.
    public let amount: SessionAmount

    /// The row of a place in a session's ledger.
    public init(_ entry: LedgerEntry, context: SentenceContext) {
        let card = DestinationRow(entry, context: context)
        place = entry.place
        group = SessionGroup(entry)
        title = card.title
        detail = switch entry.destination.naming {
        case .service, .host: nil
        case let .address(address, _): address.localNetwork.map { DestinationRow.Line(Self.on($0)) }
        case .thisMac: card.detail
        case .notKept: DestinationRow.Line(Self.notKept(entry.connections, context.formatter))
        }
        status = card.status
        amount = SessionAmount(entry, status: card.status, formatter: context.formatter)
    }

    /// "on a private network": what a sentence says of such an address (`Destination.sentencePhrase`), beside it.
    private static func on(_ network: LocalNetwork) -> String {
        switch network {
        case .linkLocal: SessionKey.onLocalNetwork.text()
        case .privateUse: SessionKey.onPrivateNetwork.text()
        }
    }

    /// "Sight couldn't keep where at least 3 connections went."
    private static func notKept(_ connections: LedgerCounted, _ formatter: SightFormatter) -> String {
        let count = formatter.count(connections.number)
        return Plural.key(for: connections.number, one: SessionKey.placeNotKept, other: .placesNotKept)
            .text(connections.isExact ? count : ConnectionPhrase.atLeast.text(count))
    }
}

extension SessionPlaceRow: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<session row>"
}
