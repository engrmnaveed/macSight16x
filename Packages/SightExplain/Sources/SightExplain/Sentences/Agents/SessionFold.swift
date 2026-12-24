// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The places of a session's ledger in the order B7's "Talked to" shows them, which of them start out of sight, and
/// the line that stands for those: "6 more, all in scope."
///
/// It is for one agent's page, which has room for `rows` places and no pages of its own, so it folds more simply than
/// the day's list (`LedgerFold`). Like that one it works on the ledger's facts and makes no row.
///
/// **The order.** The groups as `SessionGroup` lists them, so that rows of one group follow each other; within a group
/// the most data first, by the amount the destinations card shows of a place, and those whose amount is not known last,
/// the one with the most connections first: where no source counts data that is the whole order. Places that carried
/// the same stand by their own bytes, so the order never changes by itself. On a day no source has names there are no
/// groups (`DayKnowledge.names`): the addresses come first, then what is not kept, and this Mac last.
///
/// **What is in sight.** Every place worth a look, however many there are and however little they carried: a note, a
/// hold, a stop; and what is not kept, since nothing else on the page says so. Then the largest of the rest, whatever
/// their group, until `rows` places are in sight.
///
/// **On a day of addresses alone this Mac is one row,** however many of its ports the session used, and one more for
/// each name the knowledge base has for one: a port is not said here, so the rows would have the same words. It is
/// always in sight, so that those out of sight are addresses alone, and with the ones in sight are as many as the
/// sentence counts (`SessionSummary`, which leaves this Mac out).
///
/// Places past the most a ledger lists are in neither: `LedgerDay.placesNotListed(context:)` says those.
public struct SessionFold: Sendable, Equatable {
    /// How many places are in sight, unless more are worth a look: B7's eight.
    public static let rows = 8

    /// Every place that has a row, in the order of the list.
    public let all: [LedgerEntry]

    /// The places that start out of sight.
    public let folded: Set<LedgerPlace>

    /// "6 more, all in scope.", or "6 more." where they are not all in scope; `nil` when every place is in sight.
    public let line: Sentence?

    /// The places in sight, in the order of the list.
    public var shown: [LedgerEntry] {
        all.filter { !folded.contains($0.place) }
    }

    /// Orders and folds the places of a session's ledger.
    public init(_ day: LedgerDay, knowing knowledge: DayKnowledge, context: SentenceContext) {
        let places = day.entries.map { Place($0, knowing: knowledge) }.sorted(by: Place.comesFirst)
        let ordered = knowledge.isOfAddressesAlone ? Self.withThisMacOnce(places) : places
        let calm = ordered.indices.filter { !ordered[$0].staysInSight }.sorted { one, other in
            // Of two that carried the same, the one that stands first in the list.
            Place.isLarger(ordered[one], ordered[other]) ?? (one < other)
        }
        let hidden = calm.dropFirst(max(0, Self.rows - (ordered.count - calm.count))).map { ordered[$0] }
        all = ordered.map(\.entry)
        folded = Set(hidden.map(\.entry.place))
        line = hidden.isEmpty ? nil : Sentence(body: Self.line(hidden, context.formatter))
    }

    /// The places, with one of this Mac's ports for all that would say the same: the first in the list's order.
    private static func withThisMacOnce(_ places: [Place]) -> [Place] {
        var names: [ServiceName?] = []
        return places.filter { place in
            guard case let .thisMac(name, _) = place.entry.destination.naming else { return true }
            guard !names.contains(name) else { return false }
            names.append(name)
            return true
        }
    }

    private static func line(_ hidden: [Place], _ formatter: SightFormatter) -> String {
        let count = formatter.count(hidden.count)
        guard hidden.allSatisfy({ $0.status == .inScope }) else { return SessionKey.more.text(count) }
        return Plural.key(for: hidden.count, one: SessionKey.oneMoreInScope, other: .moreInScope).text(count)
    }
}

/// A place with what the order and the fold read of it.
private struct Place {
    let entry: LedgerEntry
    let status: VerdictWord
    /// Whether it is in sight whatever it carried.
    let staysInSight: Bool
    /// Where its group stands in the list.
    let groupOrder: Int
    /// What it carried, or `nil` when that is not known.
    let amount: UInt64?
    /// Orders places that nothing else tells apart, the same way every time.
    let orderBytes: [UInt8]

    init(_ entry: LedgerEntry, knowing knowledge: DayKnowledge) {
        self.entry = entry
        status = VerdictWord(entry)
        staysInSight = status.isWorthALook || entry.place.isNotKept
            || (knowledge.isOfAddressesAlone && entry.place.isThisMac)
        groupOrder = Self.order(of: SessionGroup(entry), haveNames: knowledge.names)
        amount = entry.shownAmount.number
        orderBytes = entry.place.orderBytes
    }

    /// Where a group stands in the list, or with no names where a kind of place does.
    private static func order(of group: SessionGroup, haveNames: Bool) -> Int {
        guard !haveNames else { return SessionGroup.allCases.firstIndex(of: group) ?? 0 }
        return switch group {
        case .ledger(.thisMac): 2
        case .ledger(.notKept): 1
        case .ledger, .notNamed: 0
        }
    }

    /// Whether one place stands before another in the list.
    static func comesFirst(_ one: Place, _ other: Place) -> Bool {
        guard one.groupOrder == other.groupOrder else { return one.groupOrder < other.groupOrder }
        return isLarger(one, other) ?? one.orderBytes.lexicographicallyPrecedes(other.orderBytes)
    }

    /// Whether one place carried more than another, one that is not known being the least, and of two that are not
    /// known the one with more connections; `nil` when they are the same.
    static func isLarger(_ one: Place, _ other: Place) -> Bool? {
        guard one.amount != other.amount else {
            let (mine, others) = (one.entry.connections.number, other.entry.connections.number)
            return one.amount == nil && mine != others ? mine > others : nil
        }
        guard let mine = one.amount else { return false }
        return other.amount.map { mine > $0 } ?? true
    }
}

extension SessionFold: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<session fold>"
}
