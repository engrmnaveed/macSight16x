// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The lines beneath an open row (B9, at 4×): hosts, addresses, ports and connections, and what was only counted.
struct DestinationRowHostsTests {
    /// Each line's cells, with "-" where a cell is empty.
    static func lines(_ records: [Record], limits: DestinationLedger.Limits = .standard) throws -> [String] {
        let entry = try Ledgers.only(Ledgers.day(of: records, limits: limits))
        return DestinationRow.lines(entry, context: LedgerWords.context).map { line in
            [line.host?.sentence.text, line.address?.sentence.text, line.port, line.connections]
                .map { $0 ?? "-" }.joined(separator: " | ")
        }
    }

    static func record(_ host: String?, _ last: UInt8, port: UInt16 = 443) throws -> Record {
        try Record(LedgerWords.claudeCode(), Places.service("github", host: host)).with {
            $0.remote = .known(Endpoint(address: .ipv4(198, 51, 100, last), port: port))
        }
    }

    @Test func `each host has a line for each address and port, with its own connections`() throws {
        let lines = try Self.lines([
            Self.record("github.com", 1).with { $0.firstSeen = 11 },
            Self.record("github.com", 1).with { $0.firstSeen = 12 },
            Self.record("github.com", 2, port: 22).with { $0.firstSeen = 13 },
            Self.record("api.github.com", 3).with { $0.firstSeen = 14 },
        ])
        #expect(lines == [
            "github.com | 198.51.100.1 | Port 443 | 2 connections",
            "github.com | 198.51.100.2 | Port 22 | 1 connection",
            "api.github.com | 198.51.100.3 | Port 443 | 1 connection",
        ])
    }

    @Test func `connections with no host, no far end or no port say so, never a port of zero`() throws {
        let lines = try Self.lines([
            Self.record("github.com", 1),
            Self.record("github.com", 1).with { $0.remote = .unknown(.notReported) },
            Self.record(nil, 4, port: 0),
        ])
        #expect(lines == [
            "github.com | 198.51.100.1 | Port 443 | 1 connection",
            "github.com | Not known | - | 1 connection",
            "No name | 198.51.100.4 | - | 1 connection",
        ])
    }

    /// The lines' connections add up to the place's, whatever the ledger did not list.
    @Test func `hosts and addresses past the ledger's limits have a line of their own`() throws {
        let records = try (1 ... 3).flatMap { host in
            try (1 ... 3).map { try Self.record("host-\(host).github.com", UInt8($0)) }
        }
        let entry = try Ledgers.only(Ledgers.day(of: records, limits: Ledgers.limits(hosts: 2, endpoints: 2)))
        let lines = DestinationRow.lines(entry, context: LedgerWords.context)
        #expect(lines.count == 7)
        #expect(lines.map { $0.address?.sentence.text }.filter { $0 == "Other addresses" }.count == 2)
        #expect(lines.last?.host?.sentence.text == "Other hosts")
        #expect(lines.last?.address == nil && lines.last?.port == nil)
        let counted = lines.compactMap { Int($0.connections.prefix { $0.isNumber }) }
        #expect(counted.reduce(0, +) == records.count)
    }

    @Test func `an address, this Mac and what is not kept repeat no name`() throws {
        let agent = try LedgerWords.claudeCode()
        #expect(try Self.lines([Record(agent, LedgerWords.address(42))])
            == ["- | 203.0.113.42 | Port 443 | 1 connection"])
        #expect(try Self.lines([Record(agent, Places.thisMac(5432))]) == ["- | 127.0.0.1 | Port 5432 | 1 connection"])
        #expect(try Self.lines([Record(Actors.app("Safari"), .notKept)]).isEmpty)
    }

    @Test func `counts are at least wherever the place's are`() throws {
        let record = try Self.record("github.com", 1)
        let entry = try LedgerWords.entry([record, record.with { $0.id = ConnectionID() }], and: [
            LedgerWords.gap(100, 200),
        ])
        #expect(DestinationRow.lines(entry, context: LedgerWords.context).map(\.connections)
            == ["At least 2 connections"])
        let one = try LedgerWords.entry([record], and: [LedgerWords.gap(100, 200)])
        #expect(DestinationRow.lines(one, context: LedgerWords.context).map(\.connections)
            == ["At least 1 connection"])
    }
}
