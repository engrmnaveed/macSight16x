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
        #expect(rest.connections == 3)
        #expect(rest.bytes == LedgerBytes(sent: .exact(300), received: .exact(600)))
        #expect(try Ledgers.day(of: records.reversed(), limits: limits) == day)
        // As many places as the limit are all listed.
        #expect(try Ledgers.day(of: records, limits: Ledgers.limits(places: 5)).rest.isEmpty)
    }

    /// A scan makes places by the thousand. It makes addresses and ports, and those give way first.
    @Test func `a scan of addresses or of this Mac's ports takes no place from a service, a host or what is not kept`(
    ) throws {
        let known: [Record] = try [
            Record(app, .notKept), Record(app, Places.service("zz-service")), Record(app, Places.host("zz.example")),
        ]
        let scan = try (1 ... 40).flatMap { number in
            try [
                Record(app, Places.address(.ipv4(192, 0, 2, UInt8(number)))),
                Record(app, Places.thisMac(UInt16(number))),
            ]
        }
        let day = try Ledgers.day(of: scan + known, limits: Ledgers.limits(places: 5))
        #expect(Set(day.entries.map(Self.title)) == ["not kept", "zz-service", "zz.example", "address"])
        #expect(day.entries.count == 5)
        #expect(day.rest.map(\.places) == [.exact(78)])
    }

    @Test func `another account's places give way to the person's, and are added up apart`() throws {
        let another = try Actors.otherAccount()
        let records = try [
            Record(another, Places.address(.ipv4(192, 0, 2, 1))).with { $0.verdict = .stop },
            Record(another, Places.address(.ipv4(192, 0, 2, 2))).with { $0.verdict = .stop },
            Record(app, Places.host("b.example")), Record(app, Places.host("a.example")),
        ]
        let day = try Ledgers.day(of: records, limits: Ledgers.limits(places: 1))
        #expect(day.entries.map(Self.title) == ["a.example"])
        #expect(day.rest.map(\.account) == [.person, .another])
        #expect(day.rest.map(\.places) == [.exact(1), .exact(2)])
        #expect(day.rest.map(\.decisions.withoutHold.stopped) == [0, 2])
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
        // A connection that is not followed can have carried some of any amount, the rest's too.
        let unfollowed = try Ledgers.day(
            of: records.dropLast() + [Record(app, Places.host("a.example")).open(at: 12)],
            limits: Ledgers.limits(places: 1, openConnections: 0)
        )
        #expect(unfollowed.rest.first?.bytes.sent == .atLeast(100))
    }

    @Test func `places past the most told apart are at least that many`() throws {
        let limits = Ledgers.limits(places: 1, countedPlaces: 3)
        func rest(_ names: String) throws -> LedgerPlaceCount? {
            let records = try names.map { try Record(app, Places.host("\($0).example")) }
            return try Ledgers.day(of: records, limits: limits).rest.first?.places
        }
        #expect(try rest("abcdbcd") == .exact(3))
        #expect(try rest("abcdebcde") == .atLeast(3))
        #expect(DestinationLedger.Limits.standard.countedPlaces > DestinationLedger.Limits.standard.places)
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
        #expect(ledger.day.entries.first?.connections == 2)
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
        #expect(day.rest.map(\.connections) == [2])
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
        #expect(ledger.day.rest.map(\.connections) == [950])
    }
}

/// What a rest refuses when it is made from parts, as the store's roll-up will make one.
struct LedgerRestPartsTests {
    struct Case: CustomTestStringConvertible {
        let refusal: LedgerRefusal?
        let testDescription: String
        var places = LedgerPlaceCount.exact(2)
        var connections = 3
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
        Case(.noConnection, "no connection") { $0.connections = 0 },
        Case(.countNotPositive, "no place") { $0.places = .exact(0) },
        Case(.countsDisagree, "more places than connections") { $0.places = .exact(4) },
        Case(.countsDisagree, "more open than there are") { $0.open = 4 },
        Case(.countsDisagree, "decisions of fewer connections") { $0.connections = 4 },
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
