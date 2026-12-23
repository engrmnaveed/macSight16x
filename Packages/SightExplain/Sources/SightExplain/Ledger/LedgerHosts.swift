// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The hosts a place's connections were named by, through names tied to their addresses (never a claimed name), and
/// the addresses and ports they went to.
///
/// Past `DestinationLedger.Limits.hosts`, the hosts listed are the first by their bytes, whatever order they came in,
/// and the connections to the rest are counted. So two readings of one day list the same ones.
public struct LedgerHosts: Sendable, Equatable {
    /// The hosts listed, in the order they were first seen. Untrusted text.
    public let named: [LedgerHost]

    /// Connections to a host that is not listed: a count of connections, not of hosts.
    public let leftOut: Int

    /// Where the connections went that no host is tied to: to an address with no name, to this Mac, or to a service
    /// found by its address alone.
    public let notNamed: LedgerEndpoints

    /// Makes the hosts of an entry. `LedgerEntry.init` checks them against the rest of the entry.
    public init(named: [LedgerHost], leftOut: Int, notNamed: LedgerEndpoints) {
        self.named = named
        self.leftOut = leftOut
        self.notNamed = notNamed
    }
}

/// One host of a place.
public struct LedgerHost: Sendable, Equatable {
    /// The host. Untrusted text that passed the one host-name rule.
    public let host: HostName

    /// How many of the place's connections were named by it.
    public let connections: Int

    /// When one of them was first seen, no earlier than the day's start.
    public let firstSeen: Date

    /// The addresses and ports they went to.
    public let endpoints: LedgerEndpoints

    /// Makes a host. `LedgerEntry.init` checks it against the rest of the entry.
    public init(host: HostName, connections: Int, firstSeen: Date, endpoints: LedgerEndpoints) {
        self.host = host
        self.connections = connections
        self.firstSeen = firstSeen
        self.endpoints = endpoints
    }
}

/// The addresses and ports some connections went to.
///
/// Past `DestinationLedger.Limits.endpoints`, those listed are the first by address and then by port, and the
/// connections to the rest are counted.
public struct LedgerEndpoints: Sendable, Equatable {
    /// The addresses and ports listed, in the order they were first seen.
    public let named: [LedgerEndpoint]

    /// Connections to an address and port that are not listed: a count of connections.
    public let leftOut: Int

    /// Connections whose provider gave no far end.
    public let notKnown: Int

    /// Makes the addresses and ports of some connections. `LedgerEntry.init` checks them.
    public init(named: [LedgerEndpoint], leftOut: Int, notKnown: Int) {
        self.named = named
        self.leftOut = leftOut
        self.notKnown = notKnown
    }
}

/// One address and port, and how many connections went to it.
public struct LedgerEndpoint: Sendable, Hashable {
    /// The address and the port. An IPv4-mapped IPv6 address is the IPv4 address it carries.
    public let endpoint: Endpoint

    /// How many connections went to it.
    public let connections: Int

    /// Makes an address and port with its count. `LedgerEntry.init` checks it against the rest of the entry.
    public init(endpoint: Endpoint, connections: Int) {
        self.endpoint = endpoint
        self.connections = connections
    }
}

extension LedgerHosts: PlaceholderPrinting {
    /// A fixed placeholder. The hosts and the addresses are never printed.
    public static let placeholder = "<ledger hosts>"
}

extension LedgerHost: PlaceholderPrinting {
    /// A fixed placeholder. The host and its addresses are never printed.
    public static let placeholder = "<ledger host>"
}

extension LedgerEndpoints: PlaceholderPrinting {
    /// A fixed placeholder. The addresses are never printed.
    public static let placeholder = "<ledger endpoints>"
}

extension LedgerEndpoint: PlaceholderPrinting {
    /// A fixed placeholder. The address is never printed.
    public static let placeholder = "<ledger endpoint>"
}
