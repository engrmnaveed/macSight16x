// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The places of a day in the order B9's list shows them, and which of them it shows before "Show all".
///
/// It works on the ledger's facts and makes no row, so that a day of thousands of places makes the words of only those
/// that are drawn (`DestinationRow`).
///
/// **The order.** The groups as `LedgerGroup` lists them; within a group the most data first, one whose amount is not
/// known last. In Unrecognized, the rows worth a look come first, then the rest, each newest first (X5).
///
/// **What shows before "Show all".** Every row worth a look, whatever its group: a note, a hold, a stop, another
/// account's place; and the browsers' row, since nothing else says that browsers connected. Then, up to `rows` in all,
/// the largest by data of each group in turn, then the second largest, and last the calm places Sight does not
/// recognize, newest first. So a row a person may want to look at is never behind "Show all", but for a flood of them:
/// past `rowsWorthALook` the oldest are, and the footer then does not call what it hides calm.
public struct LedgerFold: Sendable, Equatable {
    /// How many rows show before "Show all", unless more are worth a look: B9's twelve.
    public static let rows = 12

    /// The most rows worth a look that show before "Show all".
    public static let rowsWorthALook = 100

    /// Every place, in the order of the list.
    public let all: [LedgerEntry]

    /// Those that show before "Show all", in the same order.
    public let shown: [LedgerEntry]

    /// "16 more services, all in scope or allowed.", or `nil` when every place shows.
    public let footer: Sentence?

    /// "Show all 28", or `nil` when every place shows.
    public let showAll: Sentence?

    /// Orders and folds the places of a day.
    public init(_ day: LedgerDay, context: SentenceContext) {
        let ordered = day.entries.map(Place.init).sorted(by: Place.comesFirst)
        let chosen = Self.chosen(of: ordered)
        all = ordered.map(\.entry)
        shown = ordered.indices.filter(chosen.contains).map { ordered[$0].entry }
        let hidden = ordered.indices.filter { !chosen.contains($0) }.map { ordered[$0] }
        guard !hidden.isEmpty else {
            footer = nil
            showAll = nil
            return
        }
        footer = Sentence(body: Self.footer(hidden, context.formatter))
        showAll = Sentence(body: LedgerFoldKey.showAll.text(context.formatter.count(ordered.count)))
    }

    /// The places that show before "Show all", by where they stand in the order.
    private static func chosen(of ordered: [Place]) -> Set<Int> {
        let always = ordered.indices.filter { ordered[$0].isWorthALook }
            .sorted { Place.isNewer(ordered[$0], ordered[$1]) }
            .prefix(rowsWorthALook)
        var chosen = Set(always).union(ordered.indices.filter { ordered[$0].group == .browsers })
        let calm = ordered.indices.filter { !ordered[$0].isWorthALook && !chosen.contains($0) }
        // Where a calm place stands in its group. All of Unrecognized comes after every rank of the others.
        var ranks: [LedgerGroup: Int] = [:]
        let ranked = calm.map { index in
            let group = ordered[index].group
            defer { ranks[group, default: 0] += 1 }
            return (index: index, rank: group == .unrecognized ? Int.max : ranks[group, default: 0])
        }
        let turns = ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
        chosen.formUnion(turns.prefix(max(0, rows - chosen.count)).map(\.index))
        return chosen
    }

    /// The line that counts what "Show all" adds. It calls them "in scope or allowed" only when each is, and
    /// "addresses" when none has a name.
    private static func footer(_ hidden: [Place], _ formatter: SightFormatter) -> String {
        let isCalm = hidden.allSatisfy { $0.status == .inScope || $0.status == .allowed }
        let isAddresses = hidden.allSatisfy(\.entry.isAddressAlone)
        let count = hidden.count
        let key: LedgerFoldKey = switch (isCalm, isAddresses) {
        case (true, false): Plural.key(for: count, one: .moreServiceCalm, other: .moreServicesCalm)
        case (true, true): Plural.key(for: count, one: .moreAddressCalm, other: .moreAddressesCalm)
        case (false, false): Plural.key(for: count, one: .moreService, other: .moreServices)
        case (false, true): Plural.key(for: count, one: .moreAddress, other: .moreAddresses)
        }
        return key.text(formatter.count(count))
    }
}

extension LedgerEntry {
    /// Whether the place is an address with no name tied to it, which no sentence calls a service.
    var isAddressAlone: Bool {
        if case .address = destination.naming {
            true
        } else {
            false
        }
    }
}

/// A place with what the order and the fold read of it.
private struct Place {
    let entry: LedgerEntry
    let group: LedgerGroup
    let status: VerdictWord
    let isWorthALook: Bool
    /// Where the group stands in the list.
    let groupOrder: Int
    /// Orders places that nothing else tells apart, the same way every time.
    let orderBytes: [UInt8]

    init(_ entry: LedgerEntry) {
        self.entry = entry
        group = LedgerGroup(entry)
        status = VerdictWord(entry)
        isWorthALook = status.isWorthALook || entry.account == .another
        groupOrder = LedgerGroup.allCases.firstIndex(of: group) ?? 0
        orderBytes = entry.place.orderBytes
    }

    /// Whether one place stands before another in the list.
    static func comesFirst(_ one: Place, _ other: Place) -> Bool {
        guard one.groupOrder == other.groupOrder else { return one.groupOrder < other.groupOrder }
        guard one.group != .unrecognized else {
            return one.isWorthALook == other.isWorthALook ? isNewer(one, other) : one.isWorthALook
        }
        let (amount, otherAmount) = (one.entry.shownAmount.number, other.entry.shownAmount.number)
        guard amount == otherAmount else {
            return (amount.map { ($0, 1) } ?? (0, 0)) > (otherAmount.map { ($0, 1) } ?? (0, 0))
        }
        return one.orderBytes.lexicographicallyPrecedes(other.orderBytes)
    }

    /// Whether one place was first seen after another.
    static func isNewer(_ one: Place, _ other: Place) -> Bool {
        guard one.entry.firstSeen == other.entry.firstSeen else { return one.entry.firstSeen > other.entry.firstSeen }
        return one.orderBytes.lexicographicallyPrecedes(other.orderBytes)
    }
}
