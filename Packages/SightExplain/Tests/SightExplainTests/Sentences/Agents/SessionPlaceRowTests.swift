// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// One place of a session's ledger in words (B7): what it is called, what the policy did and the one amount beside it.
struct SessionPlaceRowTests {
    // MARK: Where it is

    @Test func `a recognized service is its name alone, in its category`() throws {
        let row = try Sessions.row([Sessions.service("GitHub", received: 14_000_000)])
        #expect(row.words == ["Code hosting", "GitHub", "", "In scope", "received 14 MB"])
        #expect(row.title.content == .words)
    }

    /// The group says "Unrecognized" or "Not named yet", once for all its rows, so nothing goes with the name.
    @Test func `a host and an address are themselves, and their group says whether Sight looked them up`() throws {
        let host = try Sessions.row([Sessions.record(Places.host("api.b.example"))])
        #expect(host.words.prefix(3) == ["Unrecognized", "api.b.example", ""] && host.title.content == .host)
        let address = try Sessions.row([Sessions.record(LedgerWords.address(9))])
        #expect(address.words.prefix(3) == ["Unrecognized", "203.0.113.9", ""] && address.title.content == .address)
        let unnamed = try Sessions.row([Sessions.record(LedgerWords.address(9, .notCovered))])
        #expect(unnamed.words.prefix(3) == ["Not named yet", "203.0.113.9", ""] && unnamed.title.content == .address)
    }

    /// What the address alone says goes beside it, whether or not a source gives names, as in a sentence (copy guide
    /// §5). One that has a name is its name alone.
    @Test func `an address of a local network says which kind, and never whose`() throws {
        let kinds: [(InternetAddress, String)] = [
            (.ipv4(169, 254, 7, 12), "on a local network"),
            (.ipv6(high: 0xFE80_0000_0000_0000, low: 9), "on a local network"),
            (.ipv4(192, 168, 1, 20), "on a private network"),
            (.ipv4(10, 0, 0, 7), "on a private network"),
            (.ipv4(100, 64, 0, 7), ""),
            (.ipv4(203, 0, 113, 9), ""),
        ]
        for (address, words) in kinds {
            for reason in [UnknownReason.notCovered, .notReported] {
                let row = try Sessions.row([Sessions.record(Places.address(address, reason))])
                #expect(row.words[2] == words, "\(address) \(reason)")
                #expect(row.title.content == .address && row.detail?.content ?? .words == .words)
                // The same words as the sentence of the same connection.
                let sentence = try Places.address(address, reason).sentencePhrase(Sessions.context)
                #expect(words.isEmpty || sentence.hasPrefix("an address \(words) ("), "\(sentence)")
            }
        }
        #expect(try Sessions.row([Sessions.record(Places.host("printer.b.example"))]).detail == nil)
    }

    @Test func `a port of this Mac is this Mac, in the words of the destinations card`() throws {
        let row = try Sessions.row([Sessions.record(Places.thisMac(5432), received: 96000)])
        #expect(row.words == ["This Mac", "This Mac", "this Mac only", "In scope", "received 96 KB"])
    }

    /// The name of a place is the destinations card's own line, with its span, so that the two cards say one place
    /// alike.
    @Test func `every place is named as on the destinations card`() throws {
        for place in try GeneratedStream.Maker.destinations() {
            let entry = try Ledgers.only(Sessions.day([Sessions.record(place)]))
            let row = SessionPlaceRow(entry, context: Sessions.context)
            let card = DestinationRow(entry, context: Sessions.context)
            #expect(row.title == card.title && row.status == card.status && row.place == card.place)
        }
    }

    // MARK: A place not kept

    /// The lead's ruling: the row says how many connections there were and that where they went was not kept, in words
    /// that name no browser. A listed browser's connection can be given to a session by a later answer, and inside it
    /// the connection is the session's.
    @Test(arguments: [Destination.notKept, .ofBrowser])
    func `a place not kept says how many connections, and names no browser`(_ destination: Destination) throws {
        let one = try Sessions.record(destination, received: 5000)
        #expect(try Sessions.row([one]).words == [
            "Not kept", "Not kept", "Sight couldn't keep the address of 1 connection.", "In scope", "received 5.0 KB",
        ])
        let three = try (0 ..< 3).map { _ in try Sessions.record(destination) }
        #expect(try Sessions.row(three).words[2] == "Sight couldn't keep the addresses of 3 connections.")
        let gap = try LedgerWords.gap(30, 40)
        #expect(try Sessions.row(three, and: [gap]).words[2]
            == "Sight couldn't keep the addresses of at least 3 connections.")
        #expect(try Sessions.row([one], and: [gap]).words[2]
            == "Sight couldn't keep the address of at least 1 connection.")
        #expect(try Sessions.row(three).words.allSatisfy { !$0.lowercased().contains("browser") })
    }

    // MARK: The amount

    @Test func `the amount is the larger direction, and says which`() throws {
        let place = try LedgerWords.service("svc", "Svc", owner: nil, category: .codeHosting)
        func amount(_ sent: UInt64, _ received: UInt64) throws -> String {
            try Sessions.row([Sessions.record(place, sent: sent, received: received)]).amount.text
        }
        #expect(try amount(8000, 200) == "sent 8.0 KB")
        #expect(try amount(200, 8000) == "received 8.0 KB")
        #expect(try amount(8000, 8000) == "received 8.0 KB")
        #expect(try amount(0, 1) == "received 1 byte")
        #expect(try amount(0, 0) == "nothing was sent or received")
    }

    /// What left this Mac is the question at a place Sight does not recognize, as on the destinations card.
    @Test func `an unrecognized place says what was sent, however much came back`() throws {
        func amount(_ sent: UInt64, _ received: UInt64) throws -> String {
            try Sessions.row([Sessions.record(Places.host("api.b.example"), sent: sent, received: received)])
                .amount.text
        }
        #expect(try amount(8000, 9_000_000) == "sent 8.0 KB")
        #expect(try amount(0, 9_000_000) == "nothing was sent")
        let open = try Sessions.record(Places.host("api.b.example"), sent: 0).open(at: 30)
        #expect(try Sessions.row([open]).amount.text == "nothing was sent yet")
    }

    /// "Held" and "Stopped" say what left, never what would have been sent.
    @Test(arguments: [
        (Verdict.stop, ReasonCode.never, "Stopped"), (.hold, .scored, "Held"),
    ])
    func `a held or stopped place says what left`(verdict: Verdict, reason: ReasonCode, word: String) throws {
        let place = try LedgerWords.service("svc", "Svc", owner: nil, category: .codeHosting)
        func row(_ sent: UInt64) throws -> SessionPlaceRow {
            try Sessions.row([Sessions.record(place, sent: sent, received: 9_000_000).with {
                $0.verdict = verdict
                $0.reason = reason
            }])
        }
        #expect(try row(0).words.suffix(2) == [word, "nothing was sent"])
        #expect(try row(8000).words.suffix(2) == [word, "sent 8.0 KB"])
    }

    /// The lead's rule for every cell: with nothing counted and something perhaps missing it is not known, never "at
    /// least 0 bytes", and never nothing.
    @Test func `an amount that may be short says "at least", and one with nothing counted is not known`() throws {
        let gap = try LedgerWords.gap(30, 40)
        let service = try LedgerWords.service("svc", "Svc", owner: nil, category: .codeHosting)
        let host = try Places.host("api.b.example")
        func amount(_ place: Destination, _ sent: UInt64, _ received: UInt64) throws -> SessionAmount {
            try Sessions.row([Sessions.record(place, sent: sent, received: received)], and: [gap]).amount
        }
        #expect(try amount(service, 10, 8000).text == "received at least 8.0 KB")
        #expect(try amount(host, 8000, 10).text == "sent at least 8.0 KB")
        #expect(try amount(host, 0, 10).text == "not known")
        #expect(try amount(service, 0, 0).text == "not known")
        #expect(try amount(host, 0, 10).kind == .notKnown && amount(host, 8000, 10).kind == .atLeast)
        let blind = try Sessions.record(service).with { $0.bytes = .unknown(.notReported) }
        #expect(try Sessions.row([blind]).amount.text == "not known")
        let huge = try Sessions.record(service, sent: 0, received: .max)
        #expect(try Sessions.row([huge]).amount.text == "not known")
    }

    // MARK: A day looked at until noon and told of exactly since

    /// On such a day other rows have a name, an amount and a decision, so one without says so. It never says how many
    /// connections there were in an amount's place. On a day no source knows them the page has no place for the three
    /// (`DayKnowledge`).
    @Test func `a place seen only at looks says what is not known of it, among others of which it is`() throws {
        let address = try LedgerWords.address(9, .notCovered)
        let row = try Sessions.row([Sessions.sampled(address, from: 0), Sessions.sampled(address, from: 10)])
        #expect(row.words == ["Not named yet", "203.0.113.9", "", "Seen only", "not known"])
        let unkept = try Sessions.row([Sessions.sampled(.notKept, from: 0), Sessions.sampled(.notKept, from: 10)])
        #expect(unkept.words.dropFirst(2)
            == ["Sight couldn't keep the addresses of at least 2 connections.", "Seen only", "not known"])
    }

    /// The night's looks and the morning's counts: what the counted one carried is the least there was.
    @Test func `one connection that is counted gives the place an amount`() throws {
        let service = try LedgerWords.service("svc", "Svc", owner: nil, category: .codeHosting)
        let counted = try Sessions.record(service, sent: 10, received: 8000).with {
            $0.firstSeen = 100
            $0.end = 110
        }
        let row = try Sessions.row([Sessions.sampled(service, from: 0), counted])
        #expect(row.amount.text == "received at least 8.0 KB")
    }

    @Test func `the groups are the ledger's, with "Not named yet" before "Unrecognized"`() {
        #expect(SessionGroup.allCases.map(\.title).suffix(3) == ["Not kept", "Not named yet", "Unrecognized"])
        #expect(SessionGroup.allCases.count == LedgerGroup.allCases.count + 1)
    }

    /// A connection open since before the day whose count was next read at its end: how much of what it sent was sent
    /// today is not known, and it is known to have received nothing. "Received 0 bytes" would hide the first.
    @Test func `one way known to be nothing is not said for the other, which is not known`() throws {
        let service = try LedgerWords.service("svc", "Svc", owner: nil, category: .codeHosting)
        let ended = try Sessions.record(service, sent: 400, received: 300).with { $0.firstSeen = -50 }
        let before = ended.open(at: -10).with { $0.bytes = Record.carrying(100, 300) }
        let entry = try Ledgers.only(Sessions.day([before, ended]))
        #expect(entry.bytes == LedgerBytes(sent: .notKnown(.notReported), received: .exact(0)))
        #expect(SessionPlaceRow(entry, context: Sessions.context).amount.text == "not known")
    }

    // MARK: Privacy

    @Test func `nothing of a row is printed`() throws {
        let row = try Sessions.row([Sessions.record(Places.host("api.b.example"))])
        #expect(String(describing: row) == SessionPlaceRow.placeholder)
        #expect(String(reflecting: row) == SessionPlaceRow.placeholder)
        #expect(Mirror(reflecting: row).children.isEmpty)
    }
}
