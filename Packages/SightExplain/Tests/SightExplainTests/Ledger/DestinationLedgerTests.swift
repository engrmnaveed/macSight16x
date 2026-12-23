// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What an entry of the day's ledger is, and what of a connection's records it takes.
struct DestinationLedgerTests {
    let app: Subject
    let service: Destination

    init() throws {
        app = try Actors.app("app-a")
        service = try Places.service("svc-a", host: "api.a.example")
    }

    // MARK: One entry for each place

    @Test func `a connection is counted once, however many records it had`() throws {
        let last = Record(app, service).with { $0.bytes = Record.carrying(700, 9000) }
        let first = last.open(at: 10).with { $0.bytes = Record.carrying(0, 0) }
        let middle = last.open(at: 15).with { $0.bytes = Record.carrying(300, 4000) }
        let entry = try Ledgers.only(Ledgers.day(of: [first, middle, last]))
        #expect(entry.connections == .exact(1))
        #expect(entry.openConnections == 0)
        #expect(entry.bytes == LedgerBytes(sent: .exact(700), received: .exact(9000)))
        #expect(entry.firstSeen == Clock.at(10))
        #expect(entry.lastActivity == Clock.at(20))
    }

    @Test func `a service is one entry with the hosts its connections were named by, and none as its own`() throws {
        let records = try [
            Record(app, Places.service("svc-a", host: "cdn.a.example")).with { $0.firstSeen = 12 },
            Record(app, service),
            Record(app, service).with { $0.firstSeen = 14 },
            Record(app, Places.service("svc-a")).with { $0.firstSeen = 16 },
        ]
        let entry = try Ledgers.only(Ledgers.day(of: records))
        let kept = try #require(entry.kept)
        #expect(kept.hosts.named.map(\.host.untrusted) == ["api.a.example", "cdn.a.example"])
        #expect(kept.hosts.named.map(\.connections) == [2, 1])
        #expect(kept.hosts.named.map(\.firstSeen) == [Clock.at(10), Clock.at(12)])
        #expect(kept.hosts.leftOut == 0)
        #expect(kept.hosts.notNamed.named.map(\.connections) == [1])
        #expect(try entry.destination == Places.service("svc-a"))
        #expect(entry.destination.category == service.category && entry.destination.ownerKnown)
        #expect(entry.place == LedgerPlace(service, account: .person))
    }

    @Test func `each address and port of a host is listed with its connections, an IPv4-mapped one as IPv4`() throws {
        let mapped = InternetAddress.ipv6(high: 0, low: 0x0000_FFFF_C633_6415)
        let far = [
            Endpoint(address: .ipv4(198, 51, 100, 21), port: 443),
            Endpoint(address: .ipv4(198, 51, 100, 22), port: 443),
            Endpoint(address: .ipv4(198, 51, 100, 21), port: 8443),
            Endpoint(address: mapped, port: 443),
        ]
        var records = far.enumerated().map { offset, end in
            Record(app, service).with {
                $0.remote = .known(end)
                $0.firstSeen = 10 + Double(offset)
            }
        }
        records.append(Record(app, service).with { $0.remote = .unknown(.notReported) })
        let host = try #require(Ledgers.only(Ledgers.day(of: records)).kept?.hosts.named.first)
        #expect(host.endpoints.named == [
            LedgerEndpoint(endpoint: far[0], connections: 2),
            LedgerEndpoint(endpoint: far[1], connections: 1),
            LedgerEndpoint(endpoint: far[2], connections: 1),
        ])
        #expect(host.endpoints.leftOut == 0)
        #expect(host.endpoints.notKnown == 1)
        #expect(host.connections == 5)
    }

    /// Two destinations, and whether they are one place.
    struct Pair: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let areOne: Bool
        let make: @Sendable () throws -> [Destination]
    }

    static let pairs: [Pair] = [
        Pair(testDescription: "one service by two hosts", areOne: true) {
            try [Places.service("svc-a", host: "api.a.example"), Places.service("svc-a", host: "cdn.a.example")]
        },
        Pair(testDescription: "two services by one host", areOne: false) {
            try [Places.service("svc-a", host: "api.a.example"), Places.service("svc-b", host: "api.a.example")]
        },
        Pair(testDescription: "a service and an unrecognized host of its name", areOne: false) {
            try [Places.service("svc-a", host: "api.a.example"), Places.host("api.a.example")]
        },
        Pair(testDescription: "two hosts of one domain", areOne: false) {
            try [Places.host("a.drop.example"), Places.host("b.drop.example")]
        },
        Pair(testDescription: "one address with and without a cover for names", areOne: true) {
            try [
                Places.address(.ipv4(203, 0, 113, 1), .notReported),
                Places.address(.ipv4(203, 0, 113, 1), .notCovered),
            ]
        },
        Pair(testDescription: "an address and its IPv4-mapped form", areOne: true) {
            let mapped = InternetAddress.ipv6(high: 0, low: 0x0000_FFFF_CB00_7101)
            return try [Places.address(.ipv4(203, 0, 113, 1)), Places.address(mapped)]
        },
        Pair(testDescription: "one address with two claimed names", areOne: true) {
            let address = InternetAddress.ipv4(203, 0, 113, 1)
            return try [
                Places.address(address, claim: "a.example"), Places.address(address, claim: "github.example"),
            ]
        },
        Pair(testDescription: "two ports of this Mac", areOne: false) {
            [Places.thisMac(5432), Places.thisMac(5433)]
        },
        Pair(testDescription: "an address of this Mac's port and an unknown port", areOne: false) {
            [Places.thisMac(0), Destination(
                naming: .thisMac(name: nil, port: .unknown(.notReported)), claim: nil, category: nil, ownerKnown: false
            )]
        },
    ]

    @Test(arguments: pairs)
    func `two destinations are one entry only when they are one place`(_ pair: Pair) throws {
        let day = try Ledgers.day(of: pair.make().map { Record(app, $0) })
        #expect(day.entries.count == (pair.areOne ? 1 : 2))
        #expect(day.entries.map(\.connections.number) == (pair.areOne ? [2] : [1, 1]))
        #expect(Set(day.entries.map(\.place)).count == day.entries.count)
    }

    // MARK: A name only claimed

    @Test func `a name a program only claimed is nowhere in an entry`() throws {
        let address = InternetAddress.ipv4(203, 0, 113, 1)
        let claimed = try Ledgers.day(of: [Record(app, Places.address(address, claim: "github.example"))])
        let silent = try Ledgers.day(of: [Record(app, Places.address(address))])
        #expect(claimed == silent)
        #expect(try Ledgers.only(claimed).destination.claim == nil)
        #expect(try Ledgers.only(claimed).kept?.hosts.named.isEmpty == true)
        // Nor beside a name tied to the address, which is not the one claimed.
        let named = try Ledgers.day(of: [Record(app, Places.host("a.example", claim: "github.example"))])
        #expect(try Ledgers.only(named).destination == Places.host("a.example"))
        #expect(try Ledgers.only(named).kept?.hosts.named.map(\.host.untrusted) == ["a.example"])
    }

    // MARK: Why an address has no name

    @Test(arguments: [
        ([UnknownReason.notCovered, .notCovered], UnknownReason.notCovered),
        ([.notCovered, .notReported], .notReported),
        ([.notReported, .notCovered], .notReported),
        ([.notReported], .notReported),
    ])
    func `an address reads as one names are not covered for only when they were covered for none of its connections`(
        _ reasons: [UnknownReason], _ expected: UnknownReason
    ) throws {
        let address = InternetAddress.ipv4(203, 0, 113, 1)
        let day = try Ledgers.day(of: reasons.map { try Record(app, Places.address(address, $0)) })
        #expect(try Ledgers.only(day).destination.naming == .address(address, nameUnknown: expected))
    }

    // MARK: What a later record changes

    @Test func `a connection is in the place its latest record names, and leaves nothing behind where it was`() throws {
        let host = try Places.host("files.drop.example")
        let address = Places.thisMac(1)
        let ended = Record(app, host)
        let moved = ended.open(at: 11).with { $0.destination = address }
        #expect(try Ledgers.day(of: [moved, ended]) == Ledgers.day(of: [ended]))
        // While it is open too: the first record is the only one that named the host.
        let first = ended.open(at: 11)
        let second = first.open(at: 12).with { $0.destination = address }
        #expect(try Ledgers.day(of: [first, second]).entries.map(\.destination) == [address])
    }

    @Test func `a later record that leaves out the host or the far end of the same service keeps them`() throws {
        let end = Endpoint(address: .ipv4(198, 51, 100, 21), port: 443)
        let first = Record(app, service).open(at: 10).with { $0.remote = .known(end) }
        let last = try Record(app, Places.service("svc-a")).with {
            $0.id = first.id
            $0.remote = .unknown(.notReported)
        }
        let hosts = try #require(Ledgers.only(Ledgers.day(of: [first, last])).kept?.hosts)
        #expect(hosts.named.map(\.host.untrusted) == ["api.a.example"])
        #expect(hosts.named.first?.endpoints.named == [LedgerEndpoint(endpoint: end, connections: 1)])
    }

    @Test func `a record older than the one before it changes nothing, and an end always counts`() throws {
        let ended = Record(app, service)
        let late = ended.open(at: 15).with { $0.bytes = Record.carrying(50, 60) }
        var ledger = DestinationLedger(start: Clock.start)
        try ledger.apply([late.input])
        let day = ledger.day
        try ledger.apply([late.open(at: 12).with { $0.bytes = Record.carrying(1, 1) }.input])
        #expect(ledger.day == day)
        try ledger.apply([ended.input])
        #expect(try Ledgers.only(ledger.day).openConnections == 0)
    }

    @Test func `an open connection is counted as it stands, and once more only as the same one`() throws {
        let open = Record(app, service).open(at: 12)
        var ledger = DestinationLedger(start: Clock.start)
        try ledger.apply([open.input])
        #expect(try Ledgers.only(ledger.day).openConnections == 1)
        try ledger.apply([open.open(at: 13).input])
        #expect(try Ledgers.only(ledger.day).connections == .exact(1))
        #expect(try Ledgers.only(ledger.day).lastActivity == Clock.at(13))
    }

    // MARK: Direction

    @Test func `a connection is not known to be outbound once any of its records did not say so`() throws {
        let ended = Record(app, service)
        let doubtful = ended.open(at: 12).with { $0.direction = .unknown(.notReported) }
        let day = try Ledgers.day(of: [doubtful, ended, Record(app, service), Record(app, service).with {
            $0.direction = .known(.inbound)
        }])
        #expect(try Ledgers.only(day).notKnownOutbound == 2)
    }

    // MARK: Order

    @Test func `entries come in the order their places were first seen, and ties the same way every time`() throws {
        let destinations = try [
            Places.host("b.example"), Places.host("a.example"), Places.service("svc-a"), Places.thisMac(5432),
            Places.address(.ipv4(203, 0, 113, 1)), .notKept,
        ]
        let tied = destinations.map { Record(app, $0) }
        let first = try Record(app, Places.host("z.example")).with { $0.firstSeen = 5 }
        let day = try Ledgers.day(of: tied + [first])
        #expect(day.entries.first?.firstSeen == Clock.at(5))
        #expect(try day.entries.dropFirst().map(\.destination) == [
            .notKept, Places.service("svc-a"), Places.host("a.example"), Places.host("b.example"),
            Places.address(.ipv4(203, 0, 113, 1)), Places.thisMac(5432),
        ])
        #expect(try Ledgers.day(of: [first] + tied.reversed()) == day)
    }

    // MARK: Printing

    @Test func `nothing a ledger gives prints a name, a host or an address`() throws {
        let day = try Ledgers.day(of: [Record(app, service)])
        let entry = try Ledgers.only(day)
        let kept = try #require(entry.kept)
        let user = try #require(entry.users.named.first)
        let host = try #require(kept.hosts.named.first)
        let endpoint = try #require(host.endpoints.named.first)
        let none = try Ledgers.day(of: [Record(app, service)], limits: Ledgers.limits(places: 0))
        let rest = try #require(none.rest.first)
        var ledger = DestinationLedger(start: Clock.start)
        try ledger.apply([Record(app, service).input])
        #expect(ledger.ended.listed.count == 1)
        let values: [Any] = [
            day, rest, entry, kept, user, host, endpoint, entry.users, kept.hosts, host.endpoints, entry.place,
            entry.place.site, ledger, ledger.ended,
        ]
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            for text in ["\(value)", String(reflecting: value), dumped] {
                #expect(text.contains("<ledger"))
                #expect(!text.contains("example") && !text.contains("app-a") && !text.contains("198"))
                // Nor a name's bytes: a dump of an array of them has a line for each.
                #expect(text.split(separator: "\n").count == 1)
            }
        }
    }

    /// A tally has no placeholder of its own: its counts print, and what it is ordered by does not.
    @Test func `what is counted of a place prints the same whatever the place and its users are called`() throws {
        let id = ConnectionID()
        let dumps = try [("app-a", "a.example"), ("app-b", "b.example")].map { app, host in
            var ledger = DestinationLedger(start: Clock.start)
            try ledger.apply([Record(Actors.app(app), Places.host(host)).with { $0.id = id }.input])
            var dumped = ""
            try dump(#require(ledger.ended.listed.first), to: &dumped)
            return dumped
        }
        #expect(dumps[0].contains("<ledger order>") && !dumps[0].contains("example"))
        #expect(dumps[0] == dumps[1])
    }
}
