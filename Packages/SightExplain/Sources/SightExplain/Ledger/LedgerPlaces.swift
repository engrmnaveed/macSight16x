// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The places a day reached, up to a limit for each kind (`LedgerPlaceKind`), each with its tally, and the rest added
/// up by account.
struct LedgerPlaces: Sendable {
    private let limits: DestinationLedger.Limits
    private var lists: [LedgerPlaceKind: LedgerPlaceList] = [:]
    private var rest: [Subject.Account: LedgerRestTally] = [:]

    init(limits: DestinationLedger.Limits) {
        self.limits = limits
    }

    /// The places listed, each with its tally, in no order.
    var listed: [(place: LedgerPlace, tally: LedgerTally)] {
        lists.values.flatMap { list in list.tallies.map { (place: $0.key, tally: $0.value) } }
    }

    /// The two "Not kept" rows share the users one row used to list. A user outside either row's first
    /// `limits.users` cannot be among the first that many of both together. Merge the bounded lists once,
    /// including any open connections, to find the last key to name in each row.
    var lastUserOfOmissions: LedgerOrder? {
        guard let omitted = lists[.notKept]?.tallies,
              var users = omitted[LedgerPlace(.ofWebView, account: .person)]?.users,
              let others = omitted[LedgerPlace(.notKept, account: .person)]?.users
        else { return nil }
        users.merge(others)
        return users.items.last?.key
    }

    /// Counts a connection that carried `bytes` in a day that began at `start`. One that has ended is not open now.
    mutating func count(
        _ connection: LedgerConnection, carried bytes: LedgerBytes, start: Date, isOpenNow: Bool = false
    ) {
        let place = connection.place
        let kind = LedgerPlaceKind(place)
        // In place: a tally taken out and put back is copied with its lists.
        if lists[kind]?.count(connection, carried: bytes, start: start, isOpenNow: isOpenNow) == true {
            return
        }
        var tally = LedgerTally(place, limits: limits)
        tally.count(connection, carried: bytes, start: start, isOpenNow: isOpenNow)
        if let out = lists[kind, default: LedgerPlaceList(limit: kind.limit(limits))].add(tally, of: place) {
            rest[out.place.account, default: LedgerRestTally(limit: limits.countedPlaces)].add(out.tally, of: out.place)
        }
    }

    /// The rest of the day, the person's before another account's.
    func rest(allLeast: Bool) -> [LedgerRest] {
        [Subject.Account.person, .another].compactMap { rest[$0]?.value(account: $0, allLeast: allLeast) }
    }
}

extension LedgerPlaces: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed, nor the bytes that order them.
    static let placeholder = "<ledger places>"
}

/// Places that share one limit, apart from the others, so that a flood of one kind takes no place from another: a scan
/// of addresses leaves this Mac's ports, what is not kept and every other account's places listed.
enum LedgerPlaceKind: Hashable {
    /// What is not kept, always listed separately by reason.
    case notKept
    /// The person's places on the network.
    case network
    /// This Mac's ports, reached by the person's programs.
    case thisMac
    /// Every place of another account's.
    case anotherAccounts

    init(_ place: LedgerPlace) {
        self = switch (place.site, place.account) {
        case (.browsers, _), (.webView, _), (.notKept, _): .notKept
        case (_, .another): .anotherAccounts
        case (.thisMac, .person), (.thisMacPortNotKnown, .person): .thisMac
        case (.service, .person), (.host, .person), (.address, .person): .network
        }
    }

    /// The most places of the kind a day lists.
    func limit(_ limits: DestinationLedger.Limits) -> Int {
        switch self {
        case .notKept: .max
        case .network: limits.places
        case .thisMac: limits.thisMacPorts
        case .anotherAccounts: limits.anotherAccountsPlaces
        }
    }
}

/// The places of one kind, up to a limit.
///
/// Those listed are the first by `LedgerPlace.orderBytes`, whatever order their connections came in. As in
/// `LedgerNames`, a place that was left out once has as many places before it as the limit for good, so it is never
/// listed again, and no connection is counted twice or lost.
private struct LedgerPlaceList: Sendable {
    let limit: Int
    private(set) var tallies: [LedgerPlace: LedgerTally] = [:]

    /// The places listed, by their bytes: made when a place is first one too many, and kept from then on.
    private var order: [LedgerPlaceKey] = []

    init(limit: Int) {
        self.limit = limit
    }

    /// Counts a connection of a place that is listed. `false` when the place is not.
    mutating func count(
        _ connection: LedgerConnection, carried bytes: LedgerBytes, start: Date, isOpenNow: Bool
    ) -> Bool {
        guard let index = tallies.index(forKey: connection.place) else { return false }
        tallies.values[index].count(connection, carried: bytes, start: start, isOpenNow: isOpenNow)
        return true
    }

    /// Lists a new place, and gives what that leaves out: nothing, the last one listed, or the new one when it comes
    /// after them all.
    mutating func add(_ tally: LedgerTally, of place: LedgerPlace) -> (tally: LedgerTally, place: LedgerPlace)? {
        guard tallies.count >= limit else {
            tallies[place] = tally
            return nil
        }
        if order.isEmpty {
            order = tallies.keys.map(LedgerPlaceKey.init).sorted { $0.order < $1.order }
        }
        let key = LedgerPlaceKey(place)
        let index = order.firstIndex(from: key.order, by: \.order)
        guard index < order.count else { return (tally, place) }
        order.insert(key, at: index)
        tallies[place] = tally
        let last = order.removeLast().place
        return tallies.removeValue(forKey: last).map { ($0, last) }
    }
}

/// A place beside the bytes that order it.
private struct LedgerPlaceKey: Sendable {
    let place: LedgerPlace
    let order: LedgerOrder

    init(_ place: LedgerPlace) {
        self.place = place
        order = LedgerOrder(place)
    }
}
