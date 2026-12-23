// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The totals beside a row, and the Apps and macOS rows: a figure not known left out and never shown as zero, a lower
/// bound said with "at least", and "0 new" never said.
struct AgentTotalsSentenceTests {
    static func totals(_ services: Figure<Int>, new: Figure<Int>, sent: Figure<UInt64>) throws -> String? {
        try Sentence.serviceTotals(
            ServiceTotals(services: services, newServices: new, sent: sent),
            context: AgentsWords.context
        )?.text
    }

    /// A count known exactly.
    static func count(_ value: Int) throws -> Figure<Int> {
        try Agents.exact(value)
    }

    /// A size known exactly.
    static func bytes(_ value: UInt64) throws -> Figure<UInt64> {
        try Agents.exact(value)
    }

    static let size = UInt64(3_400_000)

    @Test func `every figure known: services, new ones and what was sent, singular and plural`() throws {
        let sent = try Self.bytes(Self.size)
        #expect(try Self.totals(Self.count(14), new: Self.count(2), sent: sent) == "14 services, 2 new · sent 3.4 MB")
        #expect(try Self.totals(Self.count(1), new: Self.count(1), sent: sent) == "1 service, 1 new · sent 3.4 MB")
        #expect(try Self.totals(Self.count(2), new: Self.count(1), sent: sent) == "2 services, 1 new · sent 3.4 MB")
        #expect(try Self.totals(Self.count(1), new: Self.count(0), sent: sent) == "1 service · sent 3.4 MB")
        #expect(try Self.totals(Self.count(1450), new: Self.count(0), sent: sent) == "1,450 services · sent 3.4 MB")
        #expect(try Self.totals(Self.count(0), new: Self.count(0), sent: Self.bytes(0)) == "0 services · sent 0 bytes")
    }

    @Test func `no new service leaves the count of new ones out, never "0 new"`() throws {
        let sent = try Self.bytes(1_100_000)
        let none = try Self.totals(Self.count(6), new: Self.count(0), sent: sent)
        #expect(none == "6 services · sent 1.1 MB")
        #expect(try Self.totals(Self.count(6), new: Agents.notKnown(Int.self), sent: sent) == none)
        #expect(try Self.totals(Self.count(6), new: Agents.atLeast(0), sent: sent) == none)
    }

    @Test func `a figure that is not known or worked out is left out, and the rest still said`() throws {
        let sent = try Self.bytes(Self.size)
        let notKnown = try Agents.notKnown(UInt64.self)
        #expect(try Self.totals(Self.count(14), new: Self.count(2), sent: notKnown) == "14 services, 2 new")
        #expect(try Self.totals(Agents.notKnown(Int.self), new: Self.count(2), sent: sent) == "Sent 3.4 MB")
        let guessed = try Figure<Int>(.known(14), coverage: .inferred)
        #expect(try Self.totals(guessed, new: Self.count(2), sent: sent) == "Sent 3.4 MB")
        #expect(try Self.totals(Self.count(14), new: guessed, sent: sent) == "14 services · sent 3.4 MB")
        let inferred = try Figure<UInt64>(.known(Self.size), coverage: .inferred)
        #expect(try Self.totals(Self.count(14), new: Self.count(0), sent: inferred) == "14 services")
        let tooLarge = UInt64(Int64.max) + 1
        #expect(try Self.totals(Self.count(14), new: Self.count(0), sent: Self.bytes(tooLarge)) == "14 services")
        #expect(try Self.totals(Self.count(14), new: Self.count(0), sent: Agents.atLeast(tooLarge)) == "14 services")
        let none = try Figure<UInt64>(.unknown(.notCovered), coverage: .unavailable)
        #expect(try Self.totals(Agents.notKnown(Int.self), new: Self.count(2), sent: none) == nil)
    }

    /// The lead's ruling on the feed's hand-back: a total that is only a lower bound is said, with "at least", and
    /// never as if it were the whole.
    @Test func `a lower bound is said with "at least", each figure for itself`() throws {
        let sent = try Self.bytes(Self.size)
        let none = try Self.count(0)
        #expect(try Self.totals(Agents.atLeast(9), new: Agents.atLeast(0), sent: Agents.atLeast(640_000))
            == "At least 9 services · sent at least 640 KB")
        #expect(try Self.totals(Agents.atLeast(9), new: none, sent: sent) == "At least 9 services · sent 3.4 MB")
        #expect(try Self.totals(Self.count(14), new: Self.count(2), sent: Agents.atLeast(Self.size))
            == "14 services, 2 new · sent at least 3.4 MB")
        #expect(try Self.totals(Agents.atLeast(9), new: Agents.atLeast(2), sent: sent)
            == "At least 9 services, at least 2 new · sent 3.4 MB")
        #expect(try Self.totals(Self.count(9), new: Agents.atLeast(2), sent: sent)
            == "9 services, at least 2 new · sent 3.4 MB")
        #expect(try Self.totals(Agents.atLeast(1), new: Self.count(1), sent: sent)
            == "At least 1 service, 1 new · sent 3.4 MB")
        #expect(try Self.totals(Agents.atLeast(1), new: none, sent: Agents.notKnown(UInt64.self))
            == "At least 1 service")
        #expect(try Self.totals(Agents.notKnown(Int.self), new: none, sent: Agents.atLeast(Self.size))
            == "Sent at least 3.4 MB")
    }

    /// "At least 0" says nothing, and would read as a zero Sight does not know to be one.
    @Test func `a lower bound of zero is left out, and an exact zero is said`() throws {
        let none = try Self.count(0)
        #expect(try Self.totals(Agents.atLeast(9), new: none, sent: Agents.atLeast(0)) == "At least 9 services")
        #expect(try Self.totals(Agents.atLeast(0), new: none, sent: Self.bytes(0)) == "Sent 0 bytes")
        #expect(try Self.totals(Agents.atLeast(0), new: none, sent: Agents.atLeast(0)) == nil)
        #expect(try Self.totals(none, new: none, sent: Self.bytes(0)) == "0 services · sent 0 bytes")
    }

    // MARK: A session that began before today

    /// Its figures are of today's part of it, beside a state such as "Always on · 19 days", so the line says so first:
    /// "9 services · sent 640 KB today" could be read as all the services it ever reached.
    @Test func `figures of today's part of a session say so before the first of them`() throws {
        func words(
            _ services: Figure<Int>,
            new: Int = 0,
            connections: Figure<Int>? = nil,
            sent: Figure<UInt64>
        ) throws -> [String?] {
            let totals = try ServiceTotals(
                services: services, newServices: Self.count(new), connections: connections, sent: sent,
                isTodaysPart: true
            )
            return [
                Sentence.serviceTotals(totals, context: AgentsWords.context)?.text,
                Sentence.sentToday(totals, context: AgentsWords.context)?.text,
            ]
        }
        let size = try Self.bytes(640_000)
        let notKnown = try Agents.notKnown(Int.self)
        #expect(try words(Self.count(9), sent: size) == ["Today: 9 services · sent 640 KB", "sent 640 KB today"])
        #expect(try words(Self.count(2), new: 1, sent: size)
            == ["Today: 2 services, 1 new · sent 640 KB", "sent 640 KB today"])
        #expect(try words(Agents.atLeast(9), sent: Agents.atLeast(640_000))
            == ["Today: at least 9 services · sent at least 640 KB", "sent at least 640 KB today"])
        #expect(try words(Self.count(9), sent: Agents.notKnown(UInt64.self)) == ["Today: 9 services", nil])
        #expect(try words(notKnown, sent: size) == ["Today: sent 640 KB", "sent 640 KB today"])
        #expect(try words(notKnown, connections: Agents.atLeast(3), sent: size)
            == ["Today: at least 3 connections · sent 640 KB", "sent 640 KB today"])
        #expect(try words(notKnown, sent: Agents.notKnown(UInt64.self)) == [nil, nil])
    }

    // MARK: Addresses and connections

    /// The lead's ruling on the feed's review: addresses with no name are said beside the services, and never as some.
    @Test func `addresses with no name are said after the services, and alone where there is none`() throws {
        func words(_ services: Figure<Int>, new: Figure<Int>, addresses: Figure<Int>) throws -> String? {
            let totals = try ServiceTotals(
                services: services, newServices: new, addresses: addresses, sent: Self.bytes(Self.size)
            )
            return Sentence.serviceTotals(totals, context: AgentsWords.context)?.text
        }
        let none = try Self.count(0)
        #expect(try words(Self.count(3), new: none, addresses: Self.count(2))
            == "3 services and 2 addresses · sent 3.4 MB")
        #expect(try words(Self.count(14), new: Self.count(2), addresses: Self.count(1))
            == "14 services, 2 new, and 1 address · sent 3.4 MB")
        #expect(try words(Self.count(1), new: none, addresses: Self.count(1))
            == "1 service and 1 address · sent 3.4 MB")
        #expect(try words(none, new: none, addresses: Self.count(1450)) == "1,450 addresses · sent 3.4 MB")
        #expect(try words(Self.count(3), new: none, addresses: none) == "3 services · sent 3.4 MB")
        #expect(try words(Agents.atLeast(9), new: Agents.atLeast(2), addresses: Agents.atLeast(2))
            == "At least 9 services, at least 2 new, and at least 2 addresses · sent 3.4 MB")
        #expect(try words(Agents.atLeast(0), new: none, addresses: Agents.atLeast(1))
            == "At least 1 address · sent 3.4 MB")
        #expect(try words(Agents.atLeast(3), new: none, addresses: Agents.atLeast(0))
            == "At least 3 services · sent 3.4 MB")
        #expect(try words(Agents.notKnown(Int.self), new: none, addresses: Agents.notKnown(Int.self)) == "Sent 3.4 MB")
        let zero = try words(none, new: none, addresses: none)
        #expect(zero == "0 services · sent 3.4 MB")
    }

    /// Decision 98: with a place not kept, connections and no count of places.
    @Test func `with connections given, they are said in place of the services`() throws {
        func words(_ connections: Figure<Int>) throws -> [String?] {
            let unknown = try Agents.notKnown(Int.self)
            let totals = try ServiceTotals(
                services: unknown, newServices: unknown, addresses: unknown, connections: connections,
                sent: Self.bytes(400)
            )
            return [
                Sentence.serviceTotals(totals, context: AgentsWords.context)?.text,
                Sentence.macOSTotals(totals, context: AgentsWords.context)?.text,
            ]
        }
        for (count, expected) in try [
            (Self.count(4), "4 connections · sent 400 bytes"), (Self.count(1), "1 connection · sent 400 bytes"),
            (Agents.atLeast(4), "At least 4 connections · sent 400 bytes"),
            (Agents.notKnown(Int.self), "Sent 400 bytes"),
        ] {
            #expect(try words(count) == [expected, expected])
        }
    }

    // MARK: Apps and macOS

    static func apps(
        _ apps: Figure<Int>,
        online: Figure<Int>,
        totals: ServiceTotals
    ) throws -> (title: String, line: String?) {
        let summary = try AppsSummary(apps: apps, onlineNow: online, totals: totals)
        return (
            Sentence.appsTitle(summary, context: AgentsWords.context).text,
            Sentence.appsTotals(summary, context: AgentsWords.context)?.text
        )
    }

    @Test func `the Apps row: its count, and online now, services and sent, each left out when not known`() throws {
        let all = try Agents.totals(9, new: 3, sent: 5_200_000)
        let twelve = try Self.count(12)
        let five = try Self.count(5)
        let unknown = try Agents.notKnown(Int.self)
        let both = try Self.apps(twelve, online: five, totals: all)
        #expect(both.title == "Apps (12)")
        #expect(both.line == "5 online now · 9 services · sent 5.2 MB")
        #expect(try Self.apps(unknown, online: five, totals: all).title == "Apps")
        #expect(try Self.apps(twelve, online: unknown, totals: all).line == "9 services · sent 5.2 MB")
        let guessed = try Figure<Int>(.known(5), coverage: .inferred)
        let worked = try Self.apps(guessed, online: guessed, totals: all)
        #expect(worked.title == "Apps" && worked.line == "9 services · sent 5.2 MB")
        let noServices = try ServiceTotals(services: unknown, newServices: Self.count(0), sent: Self.bytes(5_200_000))
        #expect(try Self.apps(twelve, online: five, totals: noServices).line == "5 online now · sent 5.2 MB")
        #expect(try Self.apps(twelve, online: unknown, totals: noServices).line == "Sent 5.2 MB")
        let nothing = try ServiceTotals(
            services: unknown,
            newServices: Self.count(0),
            sent: Agents.notKnown(UInt64.self)
        )
        #expect(try Self.apps(twelve, online: Self.count(1), totals: nothing).line == "1 online now")
        #expect(try Self.apps(twelve, online: unknown, totals: nothing).line == nil)
        #expect(try Self.apps(Self.count(1), online: Self.count(1), totals: Agents.totals(1, sent: 512)).line
            == "1 online now · 1 service · sent 512 bytes")
    }

    /// The same ruling for the Apps row's own counts, which takes the place of F8's on the review: a sampled "online
    /// now" was left out.
    @Test func `the Apps row says "at least" for a count of apps, or of those online, seen in part`() throws {
        let part = try ServiceTotals(
            services: Agents.atLeast(9), newServices: Agents.atLeast(3), sent: Agents.atLeast(5_200_000)
        )
        let seen = try Self.apps(Agents.atLeast(12), online: Agents.atLeast(5), totals: part)
        #expect(seen.title == "Apps (at least 12)")
        #expect(seen.line == "At least 5 online now · at least 9 services · sent at least 5.2 MB")
        // None of those seen is online: others may be, so nothing is said of it.
        let quiet = try Self.apps(Agents.atLeast(12), online: Agents.atLeast(0), totals: part)
        #expect(quiet.line == "At least 9 services · sent at least 5.2 MB")
        let exact = try Self.apps(Self.count(12), online: Self.count(0), totals: Agents.totals(9, sent: 5_200_000))
        #expect(exact.line == "0 online now · 9 services · sent 5.2 MB")
        #expect(Sentence.macOSTotals(part, context: AgentsWords.context)?.text
            == "At least 9 services · sent at least 5.2 MB")
    }

    @Test func `the Apps and macOS rows never say a count of new services`() throws {
        let totals = try Agents.totals(12, new: 2, sent: 1_400_000)
        #expect(Sentence.macOSTotals(totals, context: AgentsWords.context)?.text == "12 services · sent 1.4 MB")
        let apps = try Self.apps(Self.count(12), online: Self.count(5), totals: totals)
        #expect(apps.line?.contains("new") == false)
    }

    @Test func `the macOS row is the system's own name, with a span of the system's origin`() throws {
        for kind in SentenceReading.Kind.allCases {
            let reading = Sentence.macOSTitle.reading(kind)
            #expect(reading.text == "macOS")
            #expect(reading.names.count == 1)
            #expect(reading.names.first?.origin == .system)
            #expect(reading.names.first.map { String(reading.text[$0.range]) } == "macOS")
        }
        let none = try ServiceTotals(
            services: Agents.notKnown(Int.self),
            newServices: Agents.notKnown(Int.self),
            sent: Agents.notKnown(UInt64.self)
        )
        #expect(Sentence.macOSTotals(none, context: AgentsWords.context) == nil)
    }
}
