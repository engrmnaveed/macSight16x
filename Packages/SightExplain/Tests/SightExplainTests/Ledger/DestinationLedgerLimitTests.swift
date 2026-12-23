// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the ledger lists and follows at most, and how it counts the rest. The limits bound what it keeps, which these
/// tests count in elements, never in time or bytes.
struct DestinationLedgerLimitTests {
    let app: Subject
    let service: Destination

    init() throws {
        app = try Actors.app("app-a")
        service = try Places.service("svc-a", host: "api.a.example")
    }

    // MARK: What is listed

    @Test func `past the most hosts an entry lists, the first by name are listed and the rest counted`() throws {
        let hosts = ["d", "b", "e", "a", "c", "b"].map { "\($0).a.example" }
        let records = try hosts.enumerated().map { offset, host in
            try Record(app, Places.service("svc-a", host: host)).with { $0.firstSeen = 10 + Double(offset) }
        }
        let limits = Ledgers.limits(hosts: 3)
        let day = try Ledgers.day(of: records, limits: limits)
        let listed = try #require(Ledgers.only(day).kept?.hosts)
        // Listed by name, shown in the order they were first seen.
        #expect(listed.named.map(\.host.untrusted) == ["b.a.example", "a.a.example", "c.a.example"])
        #expect(listed.named.map(\.connections) == [2, 1, 1])
        #expect(listed.leftOut == 2)
        #expect(try Ledgers.only(day).connections == .exact(6))
        #expect(try Ledgers.day(of: records.reversed(), limits: limits) == day)
    }

    @Test func `past the most addresses and ports a host lists, the rest are counted`() throws {
        let records = (0 ..< 5).map { offset in
            Record(app, service).with {
                $0.remote = .known(Endpoint(address: .ipv4(198, 51, 100, UInt8(9 - offset)), port: 443))
            }
        }
        let day = try Ledgers.day(of: records, limits: Ledgers.limits(endpoints: 2))
        let host = try #require(Ledgers.only(day).kept?.hosts.named.first)
        #expect(host.endpoints.named.map(\.endpoint.address) == [.ipv4(198, 51, 100, 5), .ipv4(198, 51, 100, 6)])
        #expect(host.endpoints.leftOut == 3)
        #expect(host.connections == 5)
    }

    @Test func `past the most users an entry lists, the rest are counted, whatever order they came in`() throws {
        let records = try (0 ..< 5).map { try Record(Actors.app("app-\($0)"), service) }
        let limits = Ledgers.limits(users: 3)
        let day = try Ledgers.day(of: records, limits: limits)
        let users = try Ledgers.only(day).users
        #expect(users.named.count == 3)
        #expect(users.leftOut == 2)
        let first = records.map(\.subject.id.rawValue).sorted().prefix(3)
        #expect(Set(users.named.map(\.subject.id.rawValue)) == Set(first))
        #expect(try Ledgers.day(of: records.reversed(), limits: limits) == day)
    }

    /// A name that an open connection has while the list is full is listed only while it does.
    @Test func `an open connection that leaves gives its place in the list back`() throws {
        let records = try ["b", "c"].map { try Record(app, Places.service("svc-a", host: "\($0).a.example")) }
        let open = try Record(app, Places.service("svc-a", host: "a.a.example")).open(at: 12)
        let gone = try open.with {
            $0.destination = try Places.host("files.drop.example")
            $0.end = 20
        }
        let limits = Ledgers.limits(hosts: 2)
        var ledger = DestinationLedger(start: Clock.start, limits: limits)
        try ledger.apply((records + [open]).map { try $0.input })
        #expect(try Ledgers.only(ledger.day).kept?.hosts.named.map(\.host.untrusted) == ["a.a.example", "b.a.example"])
        try ledger.apply([gone.input])
        #expect(try ledger.day == Ledgers.day(of: records + [gone], limits: limits))
        #expect(ledger.day.entries.first?.kept?.hosts.named.count == 2)
    }

    @Test func `limits of zero list nothing and count everything`() throws {
        let limits = Ledgers.limits(users: -1, hosts: 0, endpoints: 0, gaps: 0, openConnections: 0)
        let day = try Ledgers.day(
            of: [Record(app, service), Record(app, service).open(at: 12)],
            and: [Marks.gap(50, 60)],
            limits: limits
        )
        let entry = try Ledgers.only(day)
        #expect(entry.connections == .atLeast(1))
        #expect(entry.users == LedgerUsers(named: [], leftOut: 1))
        #expect(entry.kept?.hosts.leftOut == 1)
        #expect(day.coverage.gapsLeftOut == 1 && day.coverage.notFollowed == 1)
    }

    // MARK: What is followed

    @Test func `a connection past the most followed is counted once, when it ends, and no total is exact`() throws {
        let limits = Ledgers.limits(openConnections: 1)
        let one = Record(app, service)
        let two = Record(app, service)
        var ledger = DestinationLedger(start: Clock.start, limits: limits)
        try ledger.apply([one.open(at: 11).input, two.open(at: 12).input, two.open(at: 13).input])
        #expect(ledger.day.coverage.notFollowed == 2)
        #expect(!ledger.day.coverage.countsEveryConnection)
        #expect(try Ledgers.only(ledger.day).connections == .atLeast(1))
        #expect(try Ledgers.only(ledger.day).bytes.sent == .atLeast(100))
        try ledger.apply([one.input, two.input])
        #expect(try Ledgers.only(ledger.day).connections == .atLeast(2))
        #expect(try Ledgers.only(ledger.day).bytes.sent == .atLeast(200))
    }

    @Test func `as many connections as a stream may hold open are followed`() throws {
        let most = ProviderStream.openRecordLimit
        let day = try Ledgers.day(of: (0 ..< most).map { _ in Record(app, service).open(at: 12) })
        #expect(try Ledgers.only(day).openConnections == most)
        #expect(day.coverage.notFollowed == 0)
        #expect(DestinationLedger.Limits.standard.openConnections == most)
    }

    // MARK: What is kept

    /// Its memory is bounded by the places: ten thousand of them, each with connections from many users to many hosts
    /// and addresses, and as many connections again change nothing but the counts.
    @Test func `what a ledger keeps grows with the places and not with the connections`() throws {
        let users = try (0 ..< 6).map { try Actors.app("app-\($0)") }
        let hosts = try (0 ..< 7).map { try Places.service("svc-a", host: "h\($0).a.example") }
        let limits = Ledgers.limits(users: 4, hosts: 5, endpoints: 3)
        var ledger = DestinationLedger(start: Clock.start, limits: limits)
        for round in 1 ... 2 {
            for place in 0 ..< 10000 {
                try ledger.apply([Record(users[place % 6], Places.host("h\(place).code.example")).input])
            }
            for number in 0 ..< 2000 {
                try ledger.apply([Record(users[number % 6], hosts[number % 7]).with {
                    $0.remote = .known(Endpoint(address: .ipv4(198, 51, 100, UInt8(number % 200)), port: 443))
                }.input])
            }
            #expect(ledger.followed.isEmpty)
            #expect(ledger.ended.listed.count == 10001)
            let service = LedgerPlace(hosts[0], account: .person)
            let busy = try #require(ledger.ended.listed.first { $0.place == service }?.tally)
            #expect(busy.connections == 2000 * round)
            #expect(busy.users.items.count == 4)
            #expect(busy.kept?.hosts.items.count == 5)
            #expect(busy.kept?.hosts.items.allSatisfy { $0.endpoints.names.items.count == 3 } == true)
        }
        #expect(ledger.day.entries.count == 10001)
    }
}
