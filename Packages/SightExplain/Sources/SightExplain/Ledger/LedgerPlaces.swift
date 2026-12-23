// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The places a day reached, up to a limit, each with its tally, and the rest added up by account.
///
/// The places listed are the first by `LedgerPlace.orderBytes`, whatever order their connections came in. As in
/// `LedgerNames`, a place that was left out once has as many places before it as the limit for good, so it is never
/// listed again, and no connection is counted twice or lost.
struct LedgerPlaces: Sendable {
    private let limits: DestinationLedger.Limits

    /// The places listed.
    private(set) var listed: [LedgerPlace: LedgerTally] = [:]

    /// The places listed, by their bytes: made when a place is first one too many, and kept from then on.
    private var order: [LedgerPlaceKey] = []

    private var rest: [Subject.Account: LedgerRestTally] = [:]

    init(limits: DestinationLedger.Limits) {
        self.limits = limits
    }

    /// Counts a connection that carried `bytes` in a day that began at `start`.
    mutating func count(_ connection: LedgerConnection, carried bytes: LedgerBytes, start: Date) {
        let place = connection.place
        // In place: a tally taken out and put back is copied with its lists.
        if let index = listed.index(forKey: place) {
            listed.values[index].count(connection, carried: bytes, start: start)
            return
        }
        var tally = LedgerTally(place, limits: limits)
        tally.count(connection, carried: bytes, start: start)
        if listed.count < limits.places {
            listed[place] = tally
        } else {
            addPastLimit(tally, of: place)
        }
    }

    /// The rest of the day, the person's before another account's.
    func rest(allLeast: Bool) -> [LedgerRest] {
        [Subject.Account.person, .another].compactMap { rest[$0]?.value(account: $0, allLeast: allLeast) }
    }

    /// Lists a new place in place of the last one listed, or leaves it out when it comes after them all.
    private mutating func addPastLimit(_ tally: LedgerTally, of place: LedgerPlace) {
        if order.isEmpty {
            order = listed.keys.map(LedgerPlaceKey.init).sorted { $0.order < $1.order }
        }
        let key = LedgerPlaceKey(place)
        let index = order.firstIndex(from: key.order, by: \.order)
        guard index < order.count else {
            leaveOut(tally, of: place)
            return
        }
        order.insert(key, at: index)
        listed[place] = tally
        let last = order.removeLast().place
        if let tally = listed.removeValue(forKey: last) {
            leaveOut(tally, of: last)
        }
    }

    private mutating func leaveOut(_ tally: LedgerTally, of place: LedgerPlace) {
        rest[place.account, default: LedgerRestTally(limit: limits.countedPlaces)].add(tally, of: place)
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
