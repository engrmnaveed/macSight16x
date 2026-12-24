// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The places an open row of Glance and a row of the Now view show of a session, and the line for the rest (A3, B1).
struct TopPlacesTests {
    static func top(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        dayStart: Double = 0,
        limits: DestinationLedger.Limits = .standard,
        knowing knowledge: DayKnowledge = .everything,
        treatedAsBrowser browser: Subject? = nil
    ) throws -> TopPlaces {
        try TopPlaces(
            Sessions.day(records, and: others, start: start, dayStart: dayStart, limits: limits),
            knowing: knowledge,
            treatedAsBrowser: browser,
            context: Sessions.context
        )
    }

    static func titles(_ top: TopPlaces) -> [String] {
        top.rows.map(\.title.sentence.text)
    }

    // MARK: Which places

    /// Whoever they are: one Sight does not recognize is never put behind a service that carried less.
    @Test func `the three that carried the most show, both directions together`() throws {
        let records = try [
            Sessions.service("Small", received: 300),
            Sessions.record(Places.host("files.drop.example"), sent: 5000, received: 0),
            Sessions.service("Large", received: 9000),
            Sessions.record(Places.address(.ipv4(203, 0, 113, 42)), sent: 100, received: 600),
        ]
        for records in [records, records.reversed()] {
            #expect(try Self.titles(Self.top(records)) == ["Large", "files.drop.example", "203.0.113.42"])
        }
    }

    @Test func `one whose amount is not known comes last, and ties never change places`() throws {
        let unknown = try Sessions.service("Unknown").with { $0.bytes = .unknown(.notReported) }
        #expect(try Self.titles(Self.top([unknown, Sessions.service("Known", received: 1)])) == ["Known", "Unknown"])
        for names in [["B", "C", "A", "D"], ["D", "A", "C", "B"]] {
            let records = try names.enumerated().map { number, name in
                try Sessions.service(name).with { $0.firstSeen = Double(number) }
            }
            #expect(try Self.titles(Self.top(records)) == ["A", "B", "C"])
        }
    }

    /// Connections whose amount nothing counts, one for each moment it was last seen at.
    static func uncounted(_ place: Destination, seen moments: [Double]) throws -> [Record] {
        try moments.map { moment in
            try Sessions.record(place).with {
                $0.bytes = .unknown(.notCovered)
                $0.coverage = Record.coverage(bytes: .unavailable)
                $0.end = moment
            }
        }
    }

    /// As on a day of looks alone. The order is the same in whatever order the records come.
    @Test func `with no amount known, the most connections come first, then the latest, then by address`() throws {
        func address(_ last: UInt8) throws -> Destination {
            try Places.address(.ipv4(198, 51, 100, last), .notCovered)
        }
        let records = try Self.uncounted(address(10), seen: [50]) + Self.uncounted(address(40), seen: [90])
            + Self.uncounted(address(30), seen: [20, 21, 22]) + Self.uncounted(address(20), seen: [90])
        var random = SplitMix(seed: 7)
        for _ in 0 ..< 5 {
            let top = try Self.top(records.shuffled(using: &random))
            #expect(Self.titles(top) == ["198.51.100.30", "198.51.100.20", "198.51.100.40"])
        }
    }

    /// One that has an amount stands before every one that has none, however many connections that one had. An amount
    /// of which a part is not known is at least the part that is.
    @Test func `where some have amounts, those come first, and the others follow by their connections`() throws {
        let part = try Places.address(.ipv4(203, 0, 113, 5))
        let records = try Self.uncounted(Sessions.service("Once").destination, seen: [90])
            + Self.uncounted(Sessions.service("Twice").destination, seen: [20, 21])
            + Self.uncounted(part, seen: [30, 31, 32]) + [Sessions.record(part, sent: 0, received: 500)]
            + [Sessions.service("Known", received: 1)]
        let top = try Self.top(records)
        #expect(Self.titles(top) == ["203.0.113.5", "Known", "Twice"])
        #expect(top.rows.map(\.received) == ["at least 500 bytes", "1 byte", nil])
    }

    /// Whoever they are, with no amount too: one Sight does not recognize is never put behind a service that had
    /// fewer connections.
    @Test func `with no amount known, a place Sight does not recognize stands where its connections put it`() throws {
        let unnamed = try Places.address(.ipv4(203, 0, 113, 42))
        let services = try (1 ... 4).flatMap {
            try Self.uncounted(Sessions.service("S\($0)").destination, seen: [60, 70])
        }
        let top = try Self.top(services + Self.uncounted(unnamed, seen: [10, 11, 12]))
        #expect(Self.titles(top) == ["203.0.113.42", "S1", "S2"])
        #expect(top.more?.text == "2 more services in Agents")
    }

    /// Nothing else there says that Sight could not keep where a connection went, as on the session's page
    /// (`SessionFold`).
    @Test func `what is not kept shows whatever it carried, besides the three`() throws {
        let services = try (1 ... 4).map { try Sessions.service("S\($0)", received: 1000) }
        let notKept = try Sessions.record(.notKept, sent: 1, received: 1)
        let top = try Self.top(services + [notKept])
        #expect(Self.titles(top) == ["S1", "S2", "S3", "Not kept"])
        #expect(top.rows.last?.detail?.sentence.text == "Sight couldn't keep the address of 1 connection.")
        #expect(top.more?.text == "At least 1 more service in Agents")
        #expect(try Self.titles(Self.top([notKept] + services.prefix(2))) == ["S1", "S2", "Not kept"])
    }

    /// It takes none of the three rows, wherever its data puts it: the third of the others shows beside it.
    @Test(arguments: [900_000, 3500, 2])
    func `what is not kept takes no other place's row, however much it carried`(notKept: UInt64) throws {
        let records = try [
            Sessions.service("S1", received: 4000), Sessions.service("S2", received: 3000),
            Sessions.record(Places.host("files.drop.example"), sent: 0, received: 2500),
            Sessions.service("S3", received: 2000), Sessions.service("S4", received: 1000),
            Sessions.record(.notKept, sent: 0, received: notKept),
        ]
        let top = try Self.top(records)
        #expect(Self.titles(top).filter { $0 != "Not kept" } == ["S1", "S2", "files.drop.example"])
        #expect(Self.titles(top).firstIndex(of: "Not kept") == [900_000: 0, 3500: 1, 2: 3][notKept])
        #expect(top.more?.text == "At least 2 more services in Agents")
    }

    /// A browser an agent drives is where most of its connections go, and has no amount either.
    @Test func `with no amount known, what is not kept takes no other place's row either`() throws {
        let addresses = try (1 ... 4).flatMap { last in
            try Self.uncounted(Places.address(.ipv4(198, 51, 100, last), .notCovered), seen: [Double(90 - last)])
        }
        let top = try Self.top(addresses + Self.uncounted(.notKept, seen: [10, 11, 12]))
        #expect(Self.titles(top) == ["Not kept", "198.51.100.1", "198.51.100.2", "198.51.100.3"])
        #expect(top.more?.text == "At least 1 more address in Agents")
    }

    /// Recognition never puts a place Sight does not recognize behind one it does, in a tie either: every open
    /// connection that the first look finds has that look's moment.
    @Test func `in a tie a place Sight does not recognize stands before those it does`() throws {
        let services = try (1 ... 4).map { try Sessions.service("S\($0)").destination }
        for (unnamed, title) in try [
            (Places.address(.ipv4(203, 0, 113, 42)), "203.0.113.42"), (Places.host("z.drop.example"), "z.drop.example"),
        ] {
            let places = services + [unnamed, Places.thisMac(5432)]
            let counted = try Self.top(places.map { try Sessions.record($0, sent: 10, received: 20) })
            #expect(Self.titles(counted) == [title, "S1", "S2"], "equal amounts")
            let nothing = try Self.top(places.map { try Sessions.record($0, sent: 0, received: 0) })
            #expect(Self.titles(nothing) == [title, "S1", "S2"], "nothing carried")
            let looked = try Self.top(places.flatMap { try Self.uncounted($0, seen: [60]) })
            #expect(Self.titles(looked) == [title, "S1", "S2"], "one connection each, of one look")
        }
    }

    /// Among themselves they fold like any others, and the line counts them as addresses (the lead's ruling on the
    /// review of piece 1).
    @Test func `of many places Sight does not recognize three show, and the line counts the rest`() throws {
        let services = try (1 ... 2).map {
            try Sessions.record(Sessions.service("S\($0)").destination, sent: 0, received: 20)
        }
        let unnamed = try (1 ... 5).map { try Sessions.record(LedgerWords.address($0), sent: 0, received: 20) }
        let top = try Self.top(services + unnamed)
        #expect(top.rows.allSatisfy { $0.detail?.sentence.text == "Not recognized" } && top.rows.count == 3)
        #expect(top.more?.text == "2 more services and 2 addresses in Agents")
    }

    // MARK: The line for the rest

    @Test func `the line counts the services and the addresses that do not show`() throws {
        func line(services: Int, addresses: Int = 0) throws -> String? {
            let named = try (0 ..< services).map { try Sessions.service("S\($0)", received: 1000) }
            let unnamed = try (0 ..< addresses).map {
                try Sessions.record(LedgerWords.address(UInt8($0)), sent: 1, received: 0)
            }
            return try Self.top(named + unnamed).more?.text
        }
        #expect(try line(services: 14) == "11 more services in Agents")
        #expect(try Frames.draws("11 more services in Agents", in: ActiveRunRowTests.glance))
        #expect(try line(services: 4) == "1 more service in Agents")
        #expect(try line(services: 3) == nil)
        #expect(try line(services: 0) == nil)
        #expect(try line(services: 6, addresses: 2) == "3 more services and 2 addresses in Agents")
        #expect(try line(services: 4, addresses: 1) == "1 more service and 1 address in Agents")
        #expect(try line(services: 3, addresses: 2) == "2 more addresses in Agents")
        #expect(try line(services: 3, addresses: 1) == "1 more address in Agents")
        // One of the two addresses shows, so one does not.
        #expect(try line(services: 2, addresses: 2) == "1 more address in Agents")
    }

    @Test func `after a gap the line is at least, and none is said where there may be none`() throws {
        let gap = try LedgerWords.gap(30, 40)
        let services = try (0 ..< 9).map { try Sessions.service("S\($0)", received: 1000) }
        #expect(try Self.top(services, and: [gap]).more?.text == "At least 6 more services in Agents")
        #expect(try Self.top(Array(services.prefix(3)), and: [gap]).more == nil)
        let addresses = try (0 ..< 2).map { try Sessions.record(LedgerWords.address($0), sent: 1, received: 0) }
        #expect(try Self.top(Array(services.prefix(5)) + addresses, and: [gap]).more?.text
            == "At least 2 more services and 2 addresses in Agents")
    }

    /// Places past the most a ledger lists are counted, so the line stands for them too.
    @Test func `places the ledger only counted are in the line`() throws {
        let services = try (0 ..< 9).map { try Sessions.service("S\($0)", received: 1000) }
        let top = try Self.top(services, limits: Ledgers.limits(places: 5))
        #expect(top.rows.count == 3)
        #expect(top.more?.text == "At least 2 more services in Agents")
    }

    /// Places do not show, and how many cannot be said: the line is still there, since it is the way to them.
    @Test func `with no count to say, the line says only where the rest is`() throws {
        let worked = Record.coverage(existence: .inferred)
        let services = try (0 ..< 4).map {
            try Sessions.service("S\($0)", received: 1000).with { $0.coverage = worked }
        }
        #expect(try Self.top(services).more?.text == "More in Agents")
        #expect(try Self.top(Array(services.prefix(3))).more == nil)
    }

    @Test func `with nothing reached there is nothing to show`() throws {
        let top = try Self.top([])
        #expect(top.rows.isEmpty && top.more == nil && top.period == nil)
    }

    // MARK: Which time

    /// The Agents list says "Today: " of such a session's figures, so that none is read as all it did.
    @Test func `the figures of a session older than today are said to be today's`() throws {
        let record = try Sessions.service("GitHub").with { $0.firstSeen = 1010; $0.end = 1020 }
        let old = try Self.top([record], start: .began(Clock.at(0)), dayStart: 1000)
        #expect(old.period?.text == "Today")
        let seen = try Self.top([record], start: .seenSince(Clock.at(0)), dayStart: 1000)
        #expect(seen.period?.text == "Today")
        #expect(try Self.top([record], start: .began(Clock.at(1000)), dayStart: 1000).period == nil)
    }
}

// MARK: - A row

extension TopPlacesTests {
    static func row(_ record: Record, _ others: [Record] = [], and inputs: [BurstGrouper.Input] = []) throws
        -> TopPlaceRow
    {
        try #require(top([record] + others, and: inputs).rows.first)
    }

    static func hosted(_ hosts: [String]) throws -> [Record] {
        try hosts.enumerated().map { number, host in
            try Sessions.record(DestinationTests.service("github", "GitHub", host: host, category: "code-hosting"))
                .with { $0.firstSeen = Double(number) }
        }
    }

    @Test func `under a service is the host it was reached by, or the first and how many more`() throws {
        func detail(_ hosts: [String]) throws -> DestinationRow.Line? {
            try #require(Self.top(Self.hosted(hosts)).rows.first).detail
        }
        let one = try #require(try detail(["github.com"]))
        #expect(one.sentence.text == "github.com" && one.content == .host)
        #expect(try Frames.draws("github.com", in: ActiveRunRowTests.glance))
        #expect(try detail(["github.com", "api.github.com"])?.sentence.text == "github.com and 1 more")
        #expect(try Self.row(Sessions.service("GitHub")).detail == nil, "found by its address, it has no host")
        let some = try Self.top(
            Self.hosted(["github.com", "api.github.com", "raw.github.com"]), limits: Ledgers.limits(hosts: 1)
        )
        #expect(some.rows.first?.detail?.sentence.text.hasSuffix("and at least 1 more") == true)
    }

    @Test func `under any other place is what it is`() throws {
        func detail(_ place: Destination) throws -> String? {
            try Self.row(Sessions.record(place)).detail?.sentence.text
        }
        #expect(try detail(Places.host("files.drop.example")) == "Not recognized")
        #expect(try detail(Places.address(.ipv4(203, 0, 113, 42))) == "Not recognized")
        #expect(try detail(Places.address(.ipv4(203, 0, 113, 42), .notCovered)) == "Not named yet")
        #expect(try detail(Places.thisMac(5432)) == "this Mac only")
        #expect(try detail(.notKept) == "Sight couldn't keep the address of 1 connection.")
    }

    @Test func `each direction has its amount, and VoiceOver hears which is which`() throws {
        let row = try Self.row(Sessions.record(Places.service("npm"), sent: 120_000, received: 38_000_000))
        #expect(row.received == "38 MB" && row.sent == "120 KB")
        #expect(row.spoken == "received 38 MB and sent 120 KB")
        #expect(row.amount?.text == "received 38 MB")
        #expect(try Frames.draws(#require(row.amount).text, in: ActiveRunRowTests.window))
        let nothing = try Self.row(Sessions.record(Places.service("npm"), sent: 0, received: 0))
        #expect(nothing.received == "0 bytes" && nothing.sent == "0 bytes")
        #expect(nothing.spoken == "nothing was sent or received")
    }

    @Test func `an amount is at least what was seen, and one not known is never a zero`() throws {
        let gap = try LedgerWords.gap(30, 40)
        let short = try Self.row(
            Sessions.record(Places.service("npm"), sent: 0, received: 3_000_000), and: [gap]
        )
        #expect(short.received == "at least 3.0 MB" && short.sent == nil)
        #expect(short.spoken == "received at least 3.0 MB")
        let blind = try Self.row(Sessions.service("npm").with { $0.bytes = .unknown(.notReported) })
        #expect(blind.received == nil && blind.sent == nil)
        #expect(blind.spoken == "not known" && blind.amount?.kind == .notKnown)
        let past = try Self.row(Sessions.record(Places.service("npm"), sent: .max, received: 5))
        #expect(past.sent == nil && past.received == "5 bytes")
    }

    @Test func `nothing of them is printed`() throws {
        let top = try Self.top([Sessions.record(Places.host("api.b.example"))])
        #expect(String(describing: top) == TopPlaces.placeholder && Mirror(reflecting: top).children.isEmpty)
        let row = try #require(top.rows.first)
        #expect(String(describing: row) == TopPlaceRow.placeholder && Mirror(reflecting: row).children.isEmpty)
    }
}
