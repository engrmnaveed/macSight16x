// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The places a day reached past the most it lists: which are listed, and what is counted of the rest.
struct LedgerRestTests {
    let app: Subject

    init() throws {
        app = try Actors.app("app-a")
    }

    /// The places an entry's test names: a service's key, a host, or the kind of place.
    static func title(_ entry: LedgerEntry) -> String {
        switch entry.place.site {
        case let .service(key): key.rawValue
        case let .host(host): host.untrusted
        case .address: "address"
        case let .thisMac(port): "port \(port)"
        case .thisMacPortNotKnown: "this Mac"
        case .browsers: "browsers"
        case .webView: "web page"
        case .notKept: "not kept"
        }
    }

    // MARK: Which places are listed

    @Test func `past the most places, the first by name are listed and the rest added up, in any order`() throws {
        let records = try ["d", "b", "e", "a", "c", "e"].enumerated().map { offset, name in
            try Record(app, Places.host("\(name).example")).with { $0.firstSeen = 10 + Double(offset) }
        }
        let limits = Ledgers.limits(places: 3)
        let day = try Ledgers.day(of: records, limits: limits)
        #expect(day.entries.map(Self.title) == ["b.example", "a.example", "c.example"])
        let rest = try #require(day.rest.first)
        #expect(day.rest.count == 1)
        #expect(rest.account == .person)
        #expect(rest.places == .exact(2))
        #expect(rest.connections == .exact(3))
        #expect(rest.bytes == LedgerBytes(sent: .exact(300), received: .exact(600)))
        #expect(try Ledgers.day(of: records.reversed(), limits: limits) == day)
        // As many places as the limit are all listed.
        #expect(try Ledgers.day(of: records, limits: Ledgers.limits(places: 5)).rest.isEmpty)
    }

    /// Forty addresses, each reached once.
    private func scan(by subject: Subject) throws -> [Record] {
        try (1 ... 40).map { try Record(subject, Places.address(.ipv4(192, 0, 2, UInt8($0)))) }
    }

    /// A scan makes places by the thousand. It makes addresses, and those give way first.
    @Test func `a scan of addresses takes no place from a service or a host`() throws {
        let known = try [Record(app, Places.service("zz-service")), Record(app, Places.host("zz.example"))]
        let day = try Ledgers.day(of: scan(by: app) + known, limits: Ledgers.limits(places: 4))
        #expect(day.entries.map(Self.title).sorted() == ["address", "address", "zz-service", "zz.example"])
        #expect(day.rest.map(\.places) == [.exact(38)])
    }

    /// Each kind has a limit of its own, so none is within another's reach.
    @Test func `a scan takes no place from what is not kept, another account or this Mac's ports`() throws {
        let another = try Actors.otherAccount()
        let known: [Record] = try [
            Record(app, .notKept), Record(app, .ofBrowser), Record(another, .notKept),
            Record(app, Places.thisMac(5432)), Record(another, Places.address(.ipv4(203, 0, 113, 1))),
            Record(another, Places.thisMac(5432)),
        ]
        let limits = Ledgers.limits(places: 2, thisMacPorts: 1, anotherAccountsPlaces: 2)
        for records in try [known + scan(by: app), scan(by: app) + known] {
            let day = try Ledgers.day(of: records, limits: limits)
            #expect(day.entries.count == 8)
            #expect(Set(known.map { LedgerPlace($0.destination, account: $0.subject.account) })
                .isSubset(of: day.entries.map(\.place)))
            #expect(day.rest.map(\.account) == [.person])
            #expect(day.rest.map(\.places) == [.exact(38)])
        }
        // Nor does a scan of this Mac's ports, or one by another account.
        let ports = (1 ... 40).map { Record(app, Places.thisMac(UInt16($0))) }
        let host = try Record(app, Places.host("a.example"))
        for scan in try [ports, scan(by: another)] {
            let day = try Ledgers.day(of: scan + [Record(app, .notKept), host], limits: limits)
            #expect(Set(["not kept", "a.example"]).isSubset(of: day.entries.map(Self.title)))
            #expect(day.entries.count == (scan[0].subject == app ? 3 : 4))
        }
    }

    @Test func `another account's places past the most it may have are added up apart from the person's`() throws {
        let another = try Actors.otherAccount()
        let records = try [
            Record(another, Places.address(.ipv4(192, 0, 2, 1))).with { $0.verdict = .stop },
            Record(another, Places.address(.ipv4(192, 0, 2, 2))).with { $0.verdict = .stop },
            Record(another, Places.address(.ipv4(192, 0, 2, 3))).with { $0.verdict = .stop },
            Record(app, Places.host("b.example")), Record(app, Places.host("a.example")),
        ]
        let day = try Ledgers.day(of: records, limits: Ledgers.limits(places: 1, anotherAccountsPlaces: 1))
        #expect(day.entries.map(Self.title).sorted() == ["a.example", "address"])
        #expect(day.rest.map(\.account) == [.person, .another])
        #expect(day.rest.map(\.places) == [.exact(1), .exact(2)])
        #expect(day.rest.map(\.decisions.withoutHold.stopped) == [0, 2])
    }

    @Test func `limits of zero list no place but what is not kept`() throws {
        let limits = Ledgers.limits(places: 0, thisMacPorts: -1, anotherAccountsPlaces: 0, countedPlaces: 0)
        let records: [Record] = try [
            Record(app, .notKept), Record(app, .ofBrowser), Record(app, Places.host("a.example")),
            Record(app, Places.thisMac(5432)), Record(Actors.otherAccount(), Places.address(.ipv4(192, 0, 2, 1))),
        ]
        let day = try Ledgers.day(of: records, limits: limits)
        #expect(day.entries.map(Self.title) == ["browsers", "not kept"])
        #expect(day.rest.map(\.places) == [.atLeast(1), .exact(1)])
    }

    // MARK: What is counted of the rest

    @Test func `what was decided for the rest is counted, so a stop is never lost past the limit`() throws {
        let stopped = try Record(app, Places.host("m.example")).with {
            $0.verdict = .stop
            $0.reason = .never
        }
        let held = try Record(app, Places.host("n.example")).with {
            $0.verdict = .stop
            $0.hold = HoldFacts(id: HoldID(), attempted: .known(5), outcome: .keptStoppedByYou)
        }
        let new = try Record(app, Places.host("o.example")).with {
            $0.verdict = .note
            $0.reason = .inScopeNew
            $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(true))
        }
        let day = try Ledgers.day(
            of: [stopped, held, new, Record(app, Places.host("a.example"))],
            limits: Ledgers.limits(places: 1)
        )
        let rest = try #require(day.rest.first)
        #expect(rest.places == .exact(3))
        #expect(rest.decisions.withoutHold.stopped == 1)
        #expect(rest.decisions.holds.map(\.outcome) == [.keptStoppedByYou])
        #expect(rest.noted == 1)
    }

    @Test func `an amount of the rest is exact only when every connection's is, and none listed changes for it`(
    ) throws {
        let records = try [
            Record(app, Places.host("a.example")), Record(app, Places.host("b.example")),
            Record(app, Places.host("c.example")).with { $0.bytes = .unknown(.notReported) },
        ]
        let day = try Ledgers.day(of: records, limits: Ledgers.limits(places: 1))
        #expect(day.entries.first?.bytes.sent == .exact(100))
        #expect(day.rest.first?.bytes.sent == .atLeast(100))
        #expect(day.rest.first?.connections == .exact(2))
    }

    /// One way connections can have been made that the day does not count, or not all told of.
    @Test(arguments: ["a gap", "one not followed", "a look", "whose it was, worked out"])
    func `the rest's totals are the least there may have been wherever an entry's would be`(_ way: String) throws {
        let limits = Ledgers.limits(places: 1, openConnections: 0)
        var records = try [Record(app, Places.host("a.example")), Record(app, Places.host("b.example"))]
        let all = try Ledgers.day(of: records, limits: limits)
        let whole = try #require(all.rest.first)
        #expect(whole.places == .exact(1) && whole.connections == .exact(1) && whole.bytes.sent == .exact(100))
        if way == "one not followed" {
            try records.append(Record(app, Places.host("a.example")).open(at: 12))
        }
        if way == "a look" {
            records[1].coverage = Record.coverage(existence: .sampled)
            records[1].interval = .seconds(5)
        }
        if way == "whose it was, worked out" {
            records[1].coverage = Record.coverage(processes: .inferred)
        }
        let day = try Ledgers.day(of: records, and: way == "a gap" ? [Marks.gap(30, 40)] : [], limits: limits)
        let rest = try #require(day.rest.first)
        #expect(rest.places == .atLeast(1) && rest.connections == .atLeast(1) && rest.bytes.sent == .atLeast(100))
        // The one listed place is short only where the whole day is.
        #expect(day.entries.first?.connections == (way == "whose it was, worked out" ? .exact(1) : .atLeast(1)))
    }

    @Test func `places past the most told apart are at least that many`() throws {
        let limits = Ledgers.limits(places: 1, countedPlaces: 3)
        func rest(_ names: String) throws -> LedgerRest? {
            let records = try names.map { try Record(app, Places.host("\($0).example")) }
            return try Ledgers.day(of: records, limits: limits).rest.first
        }
        #expect(try rest("abcdbcd")?.places == .exact(3))
        #expect(try rest("abcdebcde")?.places == .atLeast(3))
        // Every connection to them is still counted.
        #expect(try rest("abcdebcde")?.connections == .exact(8))
        #expect(DestinationLedger.Limits.standard.countedPlaces > DestinationLedger.Limits.standard.places)
    }

    /// How many of the rest are this Mac's ports is the same whatever came first, past the most told apart too.
    @Test func `this Mac's ports among the rest are counted apart, in any order`() throws {
        let ports = (1 ... 5).map { Record(app, Places.thisMac(UInt16($0))) }
        let records = try scan(by: app) + ports + [ports[4]]
        for (counted, places, those) in [(65536, LedgerCounted.exact(42), 4), (3, .atLeast(3), 3)] {
            let limits = Ledgers.limits(places: 2, thisMacPorts: 1, countedPlaces: counted)
            for records in [records, records.reversed()] {
                let rest = try #require(Ledgers.day(of: records, limits: limits).rest.first)
                #expect(rest.places == places && rest.thisMacPorts == those)
            }
        }
        let addresses = try Ledgers.day(of: scan(by: app), limits: Ledgers.limits(places: 2))
        #expect(addresses.rest.map(\.thisMacPorts) == [0])
    }

    // MARK: Connections that are open

    /// The open ones are counted into a copy when the day is read, so a place they push out comes back.
    @Test func `a place that an open connection pushes out is listed again when that connection leaves`() throws {
        let limits = Ledgers.limits(places: 1)
        let ended = try Record(app, Places.host("b.example"))
        let open = try Record(app, Places.host("a.example")).open(at: 12)
        var ledger = DestinationLedger(start: Clock.start, limits: limits)
        try ledger.apply([ended.input, open.input])
        #expect(ledger.day.entries.map(Self.title) == ["a.example"])
        #expect(ledger.day.rest.map(\.places) == [.exact(1)])
        let gone = try open.with {
            $0.destination = try Places.host("b.example")
            $0.end = 20
        }
        try ledger.apply([gone.input])
        #expect(ledger.day.entries.map(Self.title) == ["b.example"])
        #expect(ledger.day.entries.first?.connections == .exact(2))
        #expect(ledger.day.rest.isEmpty)
    }

    @Test func `a place left out by ended connections and by an open one is one place`() throws {
        let limits = Ledgers.limits(places: 1)
        let left = try Places.host("b.example")
        let day = try Ledgers.day(
            of: [Record(app, Places.host("a.example")), Record(app, left), Record(app, left).open(at: 12)],
            limits: limits
        )
        #expect(day.rest.map(\.places) == [.exact(1)])
        #expect(day.rest.map(\.connections) == [.exact(2)])
        #expect(day.rest.map(\.openConnections) == [1])
    }

    // MARK: What it keeps

    @Test func `a flood of places keeps no more than the limits`() throws {
        let limits = Ledgers.limits(places: 50, countedPlaces: 80)
        var ledger = DestinationLedger(start: Clock.start, limits: limits)
        for number in 0 ..< 1000 {
            // From the last by name to the first, so that each takes another's place.
            try ledger.apply([Record(app, Places.host("h\(9999 - number).example")).input])
            #expect(ledger.ended.listed.count <= 50)
        }
        #expect(ledger.day.entries.count == 50)
        #expect(ledger.day.rest.map(\.places) == [.atLeast(80)])
        #expect(ledger.day.rest.map(\.connections) == [.exact(950)])
    }
}

/// What a rest refuses when it is made from parts, as the store's roll-up will make one.
struct LedgerRestPartsTests {
    struct Case: CustomTestStringConvertible {
        let refusal: LedgerRefusal?
        let testDescription: String
        var places = LedgerCounted.exact(2)
        var ports = 2
        var connections = LedgerCounted.exact(3)
        var open = 1
        var sent = LedgerAmount.exact(1)
        var noted = 1

        init(_ refusal: LedgerRefusal?, _ testDescription: String, _ change: (inout Case) -> Void = { _ in }) {
            self.refusal = refusal
            self.testDescription = testDescription
            change(&self)
        }

        func rest() throws -> LedgerRest {
            try LedgerRest(
                account: .person,
                places: places,
                thisMacPorts: ports,
                connections: connections,
                openConnections: open,
                bytes: LedgerBytes(sent: sent, received: .notKnown(.notCovered)),
                decisions: LedgerDecisions([LedgerDecisions.Group(
                    verdict: .note, reason: .inScopeNew, hold: nil, isOpen: false, connections: 3
                )]),
                noted: noted
            )
        }
    }

    @Test(arguments: [
        Case(nil, "parts that agree"),
        Case(nil, "a place for each connection") { $0.places = .atLeast(3) },
        Case(nil, "connections that may not be all, and places and amounts that say so") {
            $0.connections = .atLeast(3)
            $0.places = .atLeast(2)
            $0.sent = .atLeast(1)
        },
        Case(.exactOfSome, "exactly so many places of connections that may not be all") {
            $0.connections = .atLeast(3)
            $0.sent = .atLeast(1)
        },
        Case(.exactOfSome, "exactly so much sent by connections that may not be all") {
            $0.connections = .atLeast(3)
            $0.places = .atLeast(2)
        },
        Case(.noConnection, "no connection") { $0.connections = .exact(0) },
        Case(.countNotPositive, "no place") { $0.places = .exact(0) },
        Case(.countsDisagree, "more places than connections") { $0.places = .exact(4) },
        Case(.countsDisagree, "more of this Mac's ports than places") { $0.ports = 3 },
        Case(.countNotPositive, "fewer than none of this Mac's ports") { $0.ports = -1 },
        Case(.countsDisagree, "more open than there are") { $0.open = 4 },
        Case(.countsDisagree, "decisions of fewer connections") { $0.connections = .exact(4) },
        Case(.countsDisagree, "more first contacts noted than notes") { $0.noted = 4 },
        Case(.leastOfNothing, "at least nothing sent") { $0.sent = .atLeast(0) },
    ])
    func `a rest is made of parts that agree`(_ item: Case) throws {
        if let refusal = item.refusal {
            #expect(throws: refusal) { try item.rest() }
        } else {
            #expect(try item.rest().places == item.places)
        }
    }
}
