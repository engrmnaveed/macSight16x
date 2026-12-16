// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The totals beside a row, and the Apps and macOS rows: unknown or inexact figures left out, never shown as zero, and
/// "0 new" never said.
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
        #expect(try Self.totals(Self.count(6), new: Figure(.known(2), coverage: .sampled), sent: sent) == none)
    }

    @Test func `a figure that is not known or not exact is left out, and the rest still said`() throws {
        let sent = try Self.bytes(Self.size)
        let notKnown = try Agents.notKnown(UInt64.self)
        #expect(try Self.totals(Self.count(14), new: Self.count(2), sent: notKnown) == "14 services, 2 new")
        #expect(try Self.totals(Agents.notKnown(Int.self), new: Self.count(2), sent: sent) == "Sent 3.4 MB")
        let sampled = try Figure<Int>(.known(14), coverage: .sampled)
        #expect(try Self.totals(sampled, new: Self.count(2), sent: sent) == "Sent 3.4 MB")
        let inferred = try Figure<UInt64>(.known(Self.size), coverage: .inferred)
        #expect(try Self.totals(Self.count(14), new: Self.count(0), sent: inferred) == "14 services")
        let tooLarge = try Self.bytes(UInt64(Int64.max) + 1)
        #expect(try Self.totals(Self.count(14), new: Self.count(0), sent: tooLarge) == "14 services")
        let none = try Figure<UInt64>(.unknown(.notCovered), coverage: .unavailable)
        #expect(try Self.totals(Agents.notKnown(Int.self), new: Self.count(2), sent: none) == nil)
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
        let all = try Agents.totals(17, new: 3, sent: 5_200_000)
        let twelve = try Self.count(12)
        let five = try Self.count(5)
        let unknown = try Agents.notKnown(Int.self)
        let both = try Self.apps(twelve, online: five, totals: all)
        #expect(both.title == "Apps (12)")
        #expect(both.line == "5 online now · 17 services · sent 5.2 MB")
        let sampled = try Figure<Int>(.known(12), coverage: .sampled)
        #expect(try Self.apps(sampled, online: five, totals: all).title == "Apps")
        #expect(try Self.apps(unknown, online: five, totals: all).title == "Apps")
        #expect(try Self.apps(twelve, online: unknown, totals: all).line == "17 services · sent 5.2 MB")
        // A lower bound from sampling is not said (the lead's ruling F8 on the review).
        let sampledOnline = try Figure<Int>(.known(5), coverage: .sampled)
        #expect(try Self.apps(twelve, online: sampledOnline, totals: all).line == "17 services · sent 5.2 MB")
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
