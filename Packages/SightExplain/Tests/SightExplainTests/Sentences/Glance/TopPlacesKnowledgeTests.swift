// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What an open row of Glance and a row of the Now view say of a session's places, by what the day's sources can know
/// (`DayKnowledge`): on a day of looks an address stands alone, this Mac is no service, and nothing has an amount. On a
/// day that can know, a place without the fact says so, whatever it was seen by.
struct TopPlacesKnowledgeTests {
    /// So many of this Mac's ports, and so many addresses, each with its number of connections, seen at looks alone.
    static func looked(ports: Int, each port: Int, addresses: Int, each address: Int) throws -> [Record] {
        let ports = try (0 ..< ports).flatMap {
            try SessionFoldTests.seen(Places.thisMac(8000 + UInt16($0)), port)
        }
        return try ports + (0 ..< addresses).flatMap {
            try SessionFoldTests.seen(LedgerWords.address(UInt8($0 + 1), .notCovered), address)
        }
    }

    /// Each row as its name and what is under it.
    static func rows(_ top: TopPlaces) -> [String] {
        top.rows.map { row in
            [row.title.sentence.text, row.detail?.sentence.text].compactMap(\.self).joined(separator: " / ")
        }
    }

    // MARK: This Mac

    /// Its ports had the most connections, and took all three rows with the same words.
    @Test func `with four busy ports and five addresses the addresses show, and no row is this Mac's`() throws {
        let records = try Self.looked(ports: 4, each: 3, addresses: 5, each: 2)
        let top = try TopPlacesTests.top(records, knowing: .looks)
        #expect(Self.rows(top) == ["203.0.113.1", "203.0.113.2", "203.0.113.3"])
        #expect(top.more?.text == "At least 2 more addresses in Agents")
        // The page begins with the same ones.
        let page = try SessionFoldTests.fold(records, knowing: .looks)
        #expect(SessionFoldTests.titles(page.shown).prefix(3) == TopPlacesTests.titles(top)[...])
        // Where names can be known each port is a place like any other.
        let named = try TopPlacesTests.top(records)
        #expect(Self.rows(named) == Array(repeating: "This Mac / this Mac only", count: 3))
        #expect(named.more?.text == "At least 1 more service and 5 addresses in Agents")
    }

    @Test func `on a day of looks this Mac is one row, after the addresses`() throws {
        let two = try TopPlacesTests.top(Self.looked(ports: 4, each: 3, addresses: 2, each: 1), knowing: .looks)
        #expect(Self.rows(two) == ["203.0.113.1", "203.0.113.2", "This Mac / this Mac only"] && two.more == nil)
        let alone = try TopPlacesTests.top(Self.looked(ports: 4, each: 3, addresses: 0, each: 0), knowing: .looks)
        #expect(Self.rows(alone) == ["This Mac / this Mac only"] && alone.more == nil)
    }

    /// Nor is it an address, as on the page: with this Mac alone out of sight there is more, and no count of it.
    @Test func `on a day of looks the line for the rest counts no port of this Mac as a service`() throws {
        let five = try Self.looked(ports: 1, each: 1, addresses: 5, each: 2)
        #expect(try TopPlacesTests.top(five, knowing: .looks).more?.text == "At least 2 more addresses in Agents")
        #expect(try TopPlacesTests.top(five).more?.text == "At least 1 more service and 2 addresses in Agents")
        let three = try Self.looked(ports: 1, each: 1, addresses: 3, each: 2)
        #expect(try TopPlacesTests.top(three, knowing: .looks).more?.text == "More in Agents")
    }

    // MARK: What stands under a place, and its amounts

    /// There an address is all that is known of any place, and nothing says that a name is still to come. One of a
    /// local network says so, as on the session's page: that is known of the address itself. On a day that can know, no
    /// group's title says "Not named yet" here, so the row does.
    @Test(arguments: [
        (InternetAddress.ipv4(203, 0, 113, 42), nil),
        (.ipv4(192, 168, 1, 20), "on a private network"),
        (.ipv4(169, 254, 7, 12), "on a local network"),
    ])
    func `where names cannot be known an address has under it what the page has, and only a local one has any`(
        _ address: InternetAddress,
        _ words: String?
    ) throws {
        let records = try SessionFoldTests.seen(Places.address(address, .notCovered), 1)
        let row = try #require(TopPlacesTests.top(records, knowing: .looks).rows.first)
        #expect(row.detail?.sentence.text == words)
        #expect(try row.detail == Sessions.row(records).detail)
        #expect(try TopPlacesTests.top(records).rows.map(\.detail?.sentence.text) == ["Not named yet"])
    }

    /// Whether an amount is drawn goes by what the day can know, so it is not drawn there for a row that has one, and
    /// it is "not known" on any other day for a row that has none.
    @Test func `where no source counts data no place has an amount, by the day and not by the row`() throws {
        let records = try [
            Sessions.service("npm", received: 38_000_000),
            Sessions.service("GitHub").with { $0.bytes = .unknown(.notReported) },
        ]
        for row in try TopPlacesTests.top(records, knowing: .looks).rows {
            #expect(row.received == nil && row.sent == nil && row.spoken == nil && row.amount == nil)
        }
        let known = try TopPlacesTests.top(records).rows
        #expect(known.map(\.spoken) == ["received 38 MB and sent 100 bytes", "not known"])
    }

    // MARK: A session Sight treats as a browser

    /// Sight could keep its places and does not, so the row says that and never "Sight couldn't keep the addresses of 5
    /// connections." The words are the Agents list's for such an agent. What the connections carried is kept.
    @Test(arguments: [DayKnowledge.looks, .everything])
    func `the open row of a session treated as a browser says that Sight doesn't keep its places`(
        _ knowledge: DayKnowledge
    ) throws {
        let agent = try Sessions.claudeCode()
        let records = try (0 ..< 5).map { _ in try Sessions.record(.notKept, sent: 10, received: 20) }
        let top = try TopPlacesTests.top(records, knowing: knowledge, treatedAsBrowser: agent)
        #expect(Self.rows(top) == [
            "Not kept / Sight treats Claude Code as a browser and doesn't keep what it's connected to.",
        ])
        let detail = try #require(top.rows.first?.detail)
        #expect(detail.content == .words)
        #expect(detail.sentence == Sentence.treatedAsBrowser(agent, context: Sessions.context))
        #expect(top.more == nil && top.rows.first?.received == (knowledge == .looks ? nil : "100 bytes"))
        // One that Sight does not treat as one lost them.
        let other = try TopPlacesTests.top(records, knowing: knowledge)
        #expect(Self.rows(other) == ["Not kept / Sight couldn't keep the addresses of 5 connections."])
    }

    // MARK: Which time

    /// There the row over the places says which connections are open now, and these are the day's most used. "Today"
    /// keeps the one from being read as the other (the lead's ruling on Glance's review).
    @Test func `on a day of looks the places are always said to be today's`() throws {
        let records = try Self.looked(ports: 0, each: 0, addresses: 2, each: 1)
        func period(_ knowledge: DayKnowledge, start: Double = 0) throws -> String? {
            try TopPlacesTests.top(records, start: .began(Clock.at(start)), knowing: knowledge).period?.text
        }
        #expect(try period(.looks) == "Today")
        #expect(try period(.looks, start: -60) == "Today")
        #expect(try TopPlacesTests.top([], knowing: .looks).period == nil)
        // It goes by the names alone. With them it is said only of a session older than today.
        #expect(try period(DayKnowledge(names: false, amounts: true, decisions: true)) == "Today")
        #expect(try period(.everything) == nil)
        #expect(try period(DayKnowledge(names: true, amounts: false, decisions: false)) == nil)
        #expect(try period(.everything, start: -60) == "Today")
    }

    /// What stands under a place goes by the names, its amounts by the amounts, and this Mac is one row only where the
    /// day has addresses and nothing else, as on the page.
    @Test func `each part goes by its own fact`() throws {
        let records = try Self.looked(ports: 2, each: 3, addresses: 1, each: 1)
        let mac = "This Mac / this Mac only"
        let names = DayKnowledge(names: true, amounts: false, decisions: false)
        let named = try TopPlacesTests.top(records, knowing: names)
        #expect(Self.rows(named) == [mac, mac, "203.0.113.1 / Not named yet"])
        #expect(named.rows.allSatisfy { $0.spoken == nil && $0.amount == nil })
        let amounts = DayKnowledge(names: false, amounts: true, decisions: false)
        let counted = try TopPlacesTests.top(records, knowing: amounts)
        #expect(Self.rows(counted) == [mac, mac, "203.0.113.1"])
        #expect(counted.rows.allSatisfy { $0.spoken == "not known" && $0.amount?.kind == .notKnown })
    }
}
