// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// Something a place's connections share, listed in the order it was first seen.
protocol LedgerSeen: LedgerListed {
    /// When a connection of it was first seen in the day.
    var firstSeen: Date { get }
}

extension LedgerNames where Item: LedgerSeen {
    /// What is listed, in the order it was first seen, and by key where two were first seen at one moment.
    var asSeen: [Item] {
        items.sorted { ($0.firstSeen, $0.key) < ($1.firstSeen, $1.key) }
    }
}

/// One user's connections to a place, added up in any order.
struct LedgerUserTally: LedgerSeen {
    let key: LedgerOrder
    private(set) var count = 1
    private(set) var firstSeen: Date
    private var lastSeen: Date
    private var isOpenNow: Bool
    /// The subject of the connection that names the user: the first of those with the weakest rule.
    private var named: Subject
    private var sighting: LedgerSighting
    private var strength: AttributionStrength
    private var root: Observed<Bool>?

    /// One connection's user, seen from `seen` on, and whether that connection is open now.
    init(_ connection: LedgerConnection, seen: Date, isOpenNow: Bool) {
        named = connection.subject.value
        sighting = connection.sighting
        strength = named.basis.strength
        root = named.basis.sessionRootRunning
        firstSeen = seen
        lastSeen = max(connection.lastKnownOpen, seen)
        self.isOpenNow = isOpenNow
        key = LedgerOrder(bytes: named.ledgerOrderBytes)
    }

    mutating func merge(_ other: LedgerUserTally) {
        count += other.count
        firstSeen = min(firstSeen, other.firstSeen)
        lastSeen = max(lastSeen, other.lastSeen)
        isOpenNow = isOpenNow || other.isOpenNow
        let mine = BurstSubject.rank(named.basis.rule)
        let theirs = BurstSubject.rank(other.named.basis.rule)
        if (theirs, other.sighting) < (mine, sighting) {
            named = other.named.sharingAppName(with: named)
            sighting = other.sighting
        } else {
            named = named.sharingAppName(with: other.named)
        }
        strength = min(strength, other.strength)
        if let next = other.root, root.map({ BurstSubject.rank(next) < BurstSubject.rank($0) }) ?? true {
            root = next
        }
    }

    var value: LedgerUser {
        LedgerUser(
            subject: named.with(strength: strength, sessionRootRunning: root),
            connections: count,
            firstSeen: firstSeen,
            lastSeen: lastSeen,
            isOpenNow: isOpenNow
        )
    }
}

/// The connections to a place that one host named, added up in any order.
struct LedgerHostTally: LedgerSeen {
    let host: HostName
    private(set) var count: Int
    private(set) var firstSeen: Date
    private(set) var endpoints: LedgerEndpointsTally

    var key: LedgerOrder {
        LedgerOrder(bytes: host.untrustedBytes)
    }

    mutating func merge(_ other: LedgerHostTally) {
        count += other.count
        firstSeen = min(firstSeen, other.firstSeen)
        endpoints.merge(other.endpoints)
    }

    var value: LedgerHost {
        LedgerHost(host: host, connections: count, firstSeen: firstSeen, endpoints: endpoints.value)
    }
}

/// The connections to one address and port, added up in any order.
struct LedgerEndpointTally: LedgerSeen {
    let endpoint: Endpoint
    private(set) var count = 1
    private(set) var firstSeen: Date

    init(_ endpoint: Endpoint, seen: Date) {
        self.endpoint = endpoint
        firstSeen = seen
    }

    var key: LedgerOrder {
        LedgerOrder(bytes: endpoint.address.orderBytes + [UInt8(endpoint.port >> 8), UInt8(endpoint.port & 0xFF)])
    }

    mutating func merge(_ other: LedgerEndpointTally) {
        count += other.count
        firstSeen = min(firstSeen, other.firstSeen)
    }
}

/// The addresses and ports some connections went to, added up in any order.
struct LedgerEndpointsTally: Sendable {
    private(set) var names: LedgerNames<LedgerEndpointTally>
    private var notKnown = 0

    init(limit: Int) {
        names = LedgerNames(limit: limit)
    }

    mutating func count(_ endpoint: Endpoint?, seen: Date) {
        if let endpoint {
            names.add(LedgerEndpointTally(endpoint, seen: seen))
        } else {
            notKnown += 1
        }
    }

    mutating func merge(_ other: LedgerEndpointsTally) {
        names.merge(other.names)
        notKnown += other.notKnown
    }

    var value: LedgerEndpoints {
        LedgerEndpoints(
            named: names.asSeen.map { LedgerEndpoint(endpoint: $0.endpoint, connections: $0.count) },
            leftOut: names.leftOut,
            notKnown: notKnown
        )
    }
}
