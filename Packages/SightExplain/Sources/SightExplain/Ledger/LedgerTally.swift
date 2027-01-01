// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The connections counted for one place. Each is counted once, whole, and nothing is ever taken out again: a ledger
/// counts a connection here when it ends, and counts the open ones into a copy when the day is read. So nothing has
/// to be undone when a connection moves, and the order the connections are counted in does not matter.
struct LedgerTally: Sendable {
    private let limits: DestinationLedger.Limits
    private(set) var connections = 0
    private(set) var openConnections = 0
    /// Whether the system told of every connection, and of whose it was. A provider that looks at intervals misses
    /// some.
    private(set) var isToldOfAll = true
    private var notKnownOutbound = 0
    private(set) var sent = LedgerAmountTally()
    private(set) var received = LedgerAmountTally()
    private var firstSeen: Date?
    private var lastActivity: Date?
    private(set) var decisions = LedgerDecisionTally()
    /// The earliest connection, whose name for the destination the entry has.
    private var first: (sighting: LedgerSighting, destination: Destination)?
    /// Whether any connection to an address came from a provider that covers names.
    private var namesWereCovered = false
    private(set) var users: LedgerNames<LedgerUserTally>
    /// What is held only of a place that is kept: `nil` for the one that stands for what is not.
    private(set) var kept: LedgerKeptTally?

    init(_ place: LedgerPlace, limits: DestinationLedger.Limits) {
        self.limits = limits
        users = LedgerNames(limit: place.account == .person ? limits.users : 0)
        kept = place.isNotKept ? nil : LedgerKeptTally(limits: limits)
    }

    /// Counts a connection that carried `bytes` in a day that began at `start`, and is open now or not (`OpenNow`).
    mutating func count(_ connection: LedgerConnection, carried bytes: LedgerBytes, start: Date, isOpenNow: Bool) {
        let seen = max(connection.firstSeen, start)
        connections += 1
        openConnections += connection.isOpen ? 1 : 0
        isToldOfAll = isToldOfAll && connection.coverage.existence == .exact && connection.coverage.process == .exact
        notKnownOutbound += connection.isNotKnownOutbound ? 1 : 0
        sent.count(bytes.sent)
        received.count(bytes.received)
        firstSeen = min(firstSeen ?? seen, seen)
        lastActivity = max(lastActivity ?? start, connection.lastActivity, start)
        decisions.count(LedgerDecisions.Group(
            verdict: connection.verdict,
            reason: connection.reason,
            hold: connection.hold,
            isOpen: connection.isOpen,
            connections: 1
        ))
        if first.map({ connection.sighting < $0.sighting }) ?? true {
            first = (connection.sighting, connection.destination)
        }
        if case .address(_, .notReported) = connection.destination.naming {
            namesWereCovered = true
        }
        users.add(LedgerUserTally(connection, seen: seen, isOpenNow: isOpenNow))
        kept?.count(connection, seen: seen, isNew: connection.firstSeen >= start)
    }

    /// The entry, or `nil` when nothing was counted. With `allLeast`, connections may have been made in the time the
    /// ledger covers that it does not count, so neither the connections nor an amount is exact.
    func entry(account: Subject.Account, allLeast: Bool, lastUser: LedgerOrder?) -> LedgerEntry? {
        guard let first, let firstSeen, let lastActivity else { return nil }
        let allLeast = allLeast || !isToldOfAll
        return LedgerEntry(
            unchecked: destination(first.destination),
            account: account,
            users: listedUsers(through: lastUser),
            connections: LedgerCounted(connections, isExact: !allLeast),
            openConnections: openConnections,
            bytes: LedgerBytes(sent: sent.value(allLeast: allLeast), received: received.value(allLeast: allLeast)),
            firstSeen: firstSeen,
            lastActivity: lastActivity,
            notKnownOutbound: notKnownOutbound,
            decisions: LedgerDecisions(decisions),
            kept: kept?.value
        )
    }

    /// Every connection beyond the shared selection still counts against its own row.
    private func listedUsers(through last: LedgerOrder?) -> LedgerUsers {
        var leftOut = users.leftOut
        let named = users.asSeen.compactMap { user -> LedgerUser? in
            if let last, user.key > last {
                leftOut += user.count
                return nil
            }
            return user.value
        }
        return LedgerUsers(named: named, leftOut: leftOut)
    }

    private func destination(_ first: Destination) -> Destination {
        guard case let .address(address, _) = first.naming else { return first }
        return first.withoutClaim(
            named: .address(address, nameUnknown: namesWereCovered ? .notReported : .notCovered)
        )
    }
}

/// What a tally holds only of a place that is kept.
struct LedgerKeptTally: Sendable {
    private let limits: DestinationLedger.Limits
    private(set) var hosts: LedgerNames<LedgerHostTally>
    private var notNamed: LedgerEndpointsTally
    private var forActor = LedgerContactTally()
    private var forMac = LedgerContactTally()
    private(set) var noted = 0

    init(limits: DestinationLedger.Limits) {
        self.limits = limits
        hosts = LedgerNames(limit: limits.hosts)
        notNamed = LedgerEndpointsTally(limit: limits.endpoints)
    }

    /// Counts a connection seen in the day from `seen` on. One that `isNew` was first seen in the day, and only such a
    /// one can be a first contact of the day.
    mutating func count(_ connection: LedgerConnection, seen: Date, isNew: Bool) {
        var endpoints = LedgerEndpointsTally(limit: limits.endpoints)
        endpoints.count(connection.remote, seen: seen)
        if let host = connection.host {
            hosts.add(LedgerHostTally(host: host, count: 1, firstSeen: seen, endpoints: endpoints))
        } else {
            notNamed.merge(endpoints)
        }
        guard isNew else { return }
        forActor.count(connection.firstContact.forActor, at: seen)
        forMac.count(connection.firstContact.forMac, at: seen)
        if connection.firstContact.forActor == .known(true), connection.verdict == .note {
            noted += 1
        }
    }

    var value: LedgerEntry.Kept {
        LedgerEntry.Kept(
            hosts: LedgerHosts(
                named: hosts.asSeen.map(\.value),
                leftOut: hosts.leftOut,
                notNamed: notNamed.value
            ),
            firstContact: LedgerFirstContact(forActor: forActor.value, forMac: forMac.value, noted: noted)
        )
    }
}
