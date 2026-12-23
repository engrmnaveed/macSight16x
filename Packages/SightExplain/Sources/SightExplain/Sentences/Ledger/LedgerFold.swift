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
/// **What shows before "Show all".** Of the person's own places, every one worth a look, whatever its group: a note, a
/// hold, a stop; and the rows of what is not kept, the browsers' and the other, since nothing else says that their
/// programs connected. Then, up to `rows` in all, the largest by data of each group in turn, then the second largest,
/// and last the calm places Sight does not recognize, newest first. So a row a person may want to look at is never
/// behind "Show all", but for a flood of them: past `rowsWorthALook`, the places with a connection held now show first,
/// then those with one stopped, then the rest, each newest first, and the footer says how many of those it hides are
/// held and how many stopped.
///
/// **Another account's places take no row from the person's own.** They show beside them, the newest
/// `rowsOfAnotherAccount`, or as many as there is room for within `rows`.
///
/// **After it, the list is open:** it shows every place, or, of more than `rowsOpened`, that many, chosen as above. So
/// no row leaves the list when it opens. The control then does not say "all", and the footer still says how many are
/// left out.
public struct LedgerFold: Sendable, Equatable {
    /// How many rows show before "Show all", unless more are worth a look: B9's twelve.
    public static let rows = 12

    /// The most of the person's own places worth a look that show before "Show all".
    public static let rowsWorthALook = 100

    /// The most of another account's places that show before "Show all" where the person's own fill `rows`.
    public static let rowsOfAnotherAccount = 3

    /// The most rows that show after "Show all": a list has a limit until it can be read in groups (X5).
    public static let rowsOpened = 200

    /// Every place, in the order of the list.
    public let all: [LedgerEntry]

    /// Those that show, in the same order.
    public let shown: [LedgerEntry]

    /// "16 more services, all in scope or allowed.", or `nil` when every place shows.
    public let footer: Sentence?

    /// "Show all 28", or "Show the first 200" where there are more, and `nil` when every place shows or the list is
    /// open.
    public let showAll: Sentence?

    /// Orders and folds the places of a day. `isOpen` says that "Show all" was chosen.
    public init(_ day: LedgerDay, isOpen: Bool = false, context: SentenceContext) {
        let ordered = day.entries.map(Place.init).sorted(by: Place.comesFirst)
        let chosen = Self.chosen(of: ordered, isOpen: isOpen)
        all = ordered.map(\.entry)
        shown = ordered.indices.filter(chosen.contains).map { ordered[$0].entry }
        let hidden = ordered.indices.filter { !chosen.contains($0) }.map { ordered[$0] }
        guard !hidden.isEmpty else {
            footer = nil
            showAll = nil
            return
        }
        footer = Sentence(body: Self.footer(hidden, context.formatter))
        let key: LedgerFoldKey = ordered.count > Self.rowsOpened ? .showFirst : .showAll
        let count = context.formatter.count(min(ordered.count, Self.rowsOpened))
        showAll = isOpen ? nil : Sentence(body: key.text(count))
    }

    /// The places that show, by where they stand in the order.
    private static func chosen(of ordered: [Place], isOpen: Bool) -> Set<Int> {
        guard !isOpen || ordered.count > rowsOpened else { return Set(ordered.indices) }
        let own = ordered.indices.filter { !ordered[$0].isAnotherAccounts }
        let another = ordered.indices.filter { ordered[$0].isAnotherAccounts }
        // Before "Show all" another account's rows stand beside the person's own; after it they are among the rows
        // there may be, so the person's own leave them their room.
        let limit = isOpen ? rowsOpened : Self.rows
        let rows = isOpen ? limit - min(rowsOfAnotherAccount, another.count) : limit
        let notKept = own.filter { ordered[$0].entry.place.isNotKept }
        let worthALook = own.filter { ordered[$0].isWorthALook && !ordered[$0].entry.place.isNotKept }
            .sorted { Place.isMorePressing(ordered[$0], ordered[$1]) }
            .prefix(isOpen ? rows - notKept.count : rowsWorthALook)
        var chosen = Set(worthALook).union(notKept)
        let calm = own.filter { !ordered[$0].isWorthALook && !chosen.contains($0) }
        // Where a calm place stands in its group. All of Unrecognized comes after every rank of the others.
        var ranks: [LedgerGroup: Int] = [:]
        let ranked = calm.map { index in
            let group = ordered[index].group
            defer { ranks[group, default: 0] += 1 }
            return (index: index, rank: group == .unrecognized ? Int.max : ranks[group, default: 0])
        }
        let turns = ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
        chosen.formUnion(turns.prefix(max(0, rows - chosen.count)).map(\.index))
        // Another account's are in the order newest first.
        return chosen.union(another.prefix(max(rowsOfAnotherAccount, limit - chosen.count)))
    }

    /// The line that counts what "Show all" adds. It says "in scope or allowed" only when each is, and how many are
    /// held and how many were stopped, a place with both in both.
    private static func footer(_ hidden: [Place], _ formatter: SightFormatter) -> String {
        let count = hidden.count
        let more = more(hidden).text(formatter.count(count))
        if hidden.allSatisfy({ $0.status == .inScope || $0.status == .allowed }) {
            return Plural.key(for: count, one: LedgerFoldKey.oneMoreCalm, other: .moreCalm).text(more)
        }
        let (held, stopped) = (hidden.count(where: \.isHeld), hidden.count(where: \.isStopped))
        let (heldCount, stoppedCount) = (formatter.count(held), formatter.count(stopped))
        return switch (held > 0, stopped > 0) {
        case (true, true): LedgerFoldKey.moreHeldAndStopped.text(more, heldCount, stoppedCount)
        case (true, false): LedgerFoldKey.moreHeld.text(more, heldCount)
        case (false, true): LedgerFoldKey.moreStopped.text(more, stoppedCount)
        case (false, false): AgentStatusKey.oneClause.text(more)
        }
    }

    /// What the line calls the places it counts. The day's sentence (`LedgerSummary`) counts the person's own alone,
    /// as services, or as addresses where none has a name. So those words are for the person's own here too, and a
    /// count with another account's in it says "places": two counts of one word on a page are of the same things.
    private static func more(_ hidden: [Place]) -> LedgerFoldKey {
        let count = hidden.count
        guard !hidden.contains(where: \.isAnotherAccounts) else {
            return Plural.key(for: count, one: .hiddenPlace, other: .hiddenPlaces)
        }
        return hidden.allSatisfy(\.entry.isAddressAlone)
            ? Plural.key(for: count, one: .moreAddress, other: .moreAddresses)
            : Plural.key(for: count, one: .moreService, other: .moreServices)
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
    let isAnotherAccounts: Bool
    let isWorthALook: Bool
    /// Whether one of the person's connections to it is held now. Its status can be a stop's all the same.
    let isHeld: Bool
    /// Whether one of the person's connections to it was stopped.
    let isStopped: Bool
    /// Where the group stands in the list.
    let groupOrder: Int
    /// Orders places that nothing else tells apart, the same way every time.
    let orderBytes: [UInt8]

    init(_ entry: LedgerEntry) {
        self.entry = entry
        group = LedgerGroup(entry)
        status = VerdictWord(entry)
        isAnotherAccounts = entry.account == .another
        isWorthALook = status.isWorthALook || isAnotherAccounts
        isHeld = !isAnotherAccounts && entry.decisions.held > 0
        isStopped = !isAnotherAccounts && entry.decisions.stopped > 0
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

    /// Whether one place is to show rather than another where not all that are worth a look can: one with a connection
    /// that waits for the person, whenever the place was first seen, then one with a stop, then the newer.
    static func isMorePressing(_ one: Place, _ other: Place) -> Bool {
        guard one.isHeld == other.isHeld else { return one.isHeld }
        guard one.isStopped == other.isStopped else { return one.isStopped }
        return isNewer(one, other)
    }

    /// Whether one place was first seen after another.
    static func isNewer(_ one: Place, _ other: Place) -> Bool {
        guard one.entry.firstSeen == other.entry.firstSeen else { return one.entry.firstSeen > other.entry.firstSeen }
        return one.orderBytes.lexicographicallyPrecedes(other.orderBytes)
    }
}
