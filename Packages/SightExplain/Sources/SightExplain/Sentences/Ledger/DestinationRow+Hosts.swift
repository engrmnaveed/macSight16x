// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

public extension DestinationRow {
    /// One line beneath an open row (B9, at 4×): a host, an address, its port and how many connections went there.
    struct HostLine: Sendable, Hashable {
        /// The host, "No name" for a service reached with none, "Other hosts" for those the ledger only counted, or
        /// `nil` where the row itself says all there is: an address, this Mac, another account's place.
        public let host: Line?

        /// The address, "Other addresses" for those the ledger only counted, "Not known" when no far end was given, or
        /// `nil` beside "Other hosts".
        public let address: Line?

        /// "Port 443", or `nil` when there is none to show: never "Port 0".
        public let port: String?

        /// "31 connections", "At least 31 connections".
        public let connections: String
    }

    /// The lines beneath an open row, made only when one is opened: every host the ledger lists, in the order first
    /// seen, with a line for each of its addresses and ports. What the ledger only counted has a line of its own, so
    /// the lines' connections add up to the place's. Empty for a place that is not kept, which has none to show.
    static func lines(_ entry: LedgerEntry, context: SentenceContext) -> [HostLine] {
        guard let hosts = entry.kept?.hosts else { return [] }
        let count = { ConnectionsText.text($0, isExact: entry.connections.isExact, context.formatter) }
        var lines: [HostLine] = []
        for host in hosts.named {
            let name = SentenceName(host: host.host, suffixes: context.suffixes).placed(.destination, bracketed: false)
            let line = name.map { Line($0, .host) }
            lines += Self.lines(host.endpoints, of: line, context.formatter, count)
        }
        if hosts.leftOut > 0 {
            let others = Line(LedgerKey.otherHosts.text())
            lines.append(HostLine(host: others, address: nil, port: nil, connections: count(hosts.leftOut)))
        }
        return lines + Self.lines(hosts.notNamed, of: Self.noName(entry), context.formatter, count)
    }

    /// The host of the connections no host is tied to: "No name" beneath a service, and none beneath a place that is
    /// an address or this Mac already, as every place of another account's is.
    private static func noName(_ entry: LedgerEntry) -> Line? {
        guard case .service = entry.destination.naming else { return nil }
        return Line(LedgerKey.noName.text())
    }

    private static func lines(
        _ endpoints: LedgerEndpoints,
        of host: Line?,
        _ formatter: SightFormatter,
        _ count: (Int) -> String
    ) -> [HostLine] {
        var lines = endpoints.named.map { named in
            let port = formatter.port(Int(named.endpoint.port))
            return HostLine(
                host: host,
                address: Line(named.endpoint.address.sentenceText, .address),
                port: port == SightFormatter.placeholder ? nil : LedgerKey.port.text(port),
                connections: count(named.connections)
            )
        }
        if endpoints.leftOut > 0 {
            let others = Line(LedgerKey.otherAddresses.text())
            lines.append(HostLine(host: host, address: others, port: nil, connections: count(endpoints.leftOut)))
        }
        if endpoints.notKnown > 0 {
            let notKnown = Line(RowKey.notKnown.text())
            lines.append(HostLine(host: host, address: notKnown, port: nil, connections: count(endpoints.notKnown)))
        }
        return lines
    }
}

/// How many connections something had, as a cell says it: "31 connections", "At least 1 connection".
enum ConnectionsText {
    static func text(_ number: Int, isExact: Bool, _ formatter: SightFormatter) -> String {
        let count = formatter.count(number)
        guard isExact else {
            return Plural.key(for: number, one: LedgerKey.connectionAtLeast, other: .connectionsAtLeast).text(count)
        }
        return number == 1 ? AgentsListKey.connection.text(count) : CountPhrase.connections.text(count)
    }
}
