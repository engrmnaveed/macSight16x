// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a session's page says of how much of the session Sight could see.
struct SessionSeenWordsTests {
    static func day(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: AgentRun.Start = .began(Clock.at(0)),
        limits: DestinationLedger.Limits = .standard
    ) throws -> LedgerDay {
        try Sessions.day(records, and: others, start: start, limits: limits)
    }

    // MARK: A page that could not be read again

    @Test func `a page that could not be read again says so, and how old it is`() {
        let now = SampleTime.now
        func words(_ lastRead: Date) -> String {
            Sentence.sessionNotReadAgain(lastRead: lastRead, now: now, context: Formats24.context).text
        }
        let start = "Sight couldn't read this session again."
        #expect(words(now) == "\(start) This is how it was at 10:02.")
        // However short ago: "4 min ago" would grow old on a page nothing reads again.
        #expect(words(now - 240) == "\(start) This is how it was at 09:58.")
        #expect(words(now - 86400) == "\(start) This is how it was yesterday at 10:02.")
        #expect(words(now - 2 * 86400) == "\(start) This is how it was on 7 Dec at 10:02.")
        #expect(words(Date(timeIntervalSince1970: .infinity)) == start)
    }

    @Test func `its state says when it was so`() {
        let now = SampleTime.now
        func words(_ lastRead: Date) -> String {
            Sentence.sessionState(
                Sentence(body: "Working for 50 min"),
                asOf: lastRead,
                now: now,
                context: Formats24.context
            ).text
        }
        #expect(words(now) == "Working for 50 min, as of 10:02")
        #expect(words(now - 86400) == "Working for 50 min, as of yesterday at 10:02")
        #expect(words(now - 2 * 86400) == "Working for 50 min, as of 7 Dec at 10:02")
        #expect(words(Date(timeIntervalSince1970: .infinity)) == "Working for 50 min")
    }

    // MARK: Why the figures are the least there were

    @Test func `the page's line says how far the connections were read, and that Sight only looks`() throws {
        let context = Sessions.context
        func notice(_ day: LedgerDay, _ source: Coverage) -> String? {
            Sentence.sessionNotice(day, source: source, context: context)?.text
        }
        let looking = "Sight looks every 5 seconds, so short connections can be missed."
        let looks = try BurstGrouper.Input.lookedOnly(Marks.looks(0, nil))
        let sampled = try Self.day([Sessions.sampled(LedgerWords.address(9, .notCovered), from: 0)], and: [looks])
        #expect(notice(sampled, .sampled) == looking)
        #expect(try notice(Self.day([], and: [looks]), .sampled) == looking)
        #expect(try notice(Self.day([Sessions.service("GitHub")]), .exact) == nil)
        #expect(try notice(Self.day([]), .exact) == nil)

        // Read less far than now: both, that first.
        let seen = try Sessions.sampled(LedgerWords.address(9, .notCovered), from: 0).input
        let inputs = [seen, looks, Marks.watermark(60)]
        let scope = try LedgerScope(Sessions.claudeCode(), life: LedgerScope.Life(start: .began(Clock.at(0))))
        let behind = Ledgers.day(inputs, scope: scope, at: 600)
        let line = try #require(Sentence.connectionsBehind(behind, context: context)?.text)
        #expect(notice(behind, .sampled) == "\(line) \(looking)")
    }

    // MARK: No connection

    @Test func `a session with no connection says so, and only as surely as Sight could see one`() throws {
        func words(_ day: LedgerDay, _ source: Coverage) -> String? {
            Sentence.noConnections(day, source: source)?.text
        }
        let gap = try LedgerWords.gap(30, 40)
        let before = AgentRun.Start.began(Clock.at(-60))
        #expect(try words(Self.day([]), .exact) == "No connections yet.")
        #expect(try words(Self.day([]), .sampled) == "Sight hasn't seen any connections.")
        #expect(try words(Self.day([], and: [gap]), .exact) == "Sight hasn't seen any connections.")
        // First seen already running, it may have connected before.
        #expect(try words(Self.day([], start: .seenSince(Clock.at(5))), .exact)
            == "Sight hasn't seen any connections.")
        // Its ledger is of today alone.
        #expect(try words(Self.day([], start: before), .exact) == "No connections yet today.")
        #expect(try words(Self.day([], start: before), .sampled) == "Sight hasn't seen any connections today.")
        #expect(try words(Self.day([Sessions.record(.notKept)]), .exact) == nil)
        #expect(try words(Self.day([Sessions.service("A")], limits: Ledgers.limits(places: 0)), .exact) == nil)
    }

    // MARK: No command

    @Test func `a lane with no command to show says why, unless Sight knows that there were none`() throws {
        func words(_ commands: Figure<Int>, _ period: SessionSummary.Period = .session) throws -> String? {
            let none = Figure(exactly: UInt64(0))
            let summary = try SessionSummary(
                subject: Sessions.claudeCode(), services: Figure(exactly: 0), newServices: Figure(exactly: 0),
                sent: none, received: none, commands: commands, period: period
            )
            return Sentence.noCommands(summary)?.text
        }
        #expect(try words(Figure(counting: 0, weakest: .sampled)) == "Sight hasn't seen any commands.")
        #expect(try words(Figure(counting: 0, weakest: .sampled), .today) == "Sight hasn't seen any commands today.")
        #expect(try words(Figure(notKnown: .notCovered)) == "Commands aren't being watched.")
        #expect(try words(Figure(exactly: 0)) == nil)
        #expect(try words(Figure(counting: 1, weakest: .sampled)) == nil)
    }

    // MARK: No name or no amount

    @Test func `what no source sees is said once under the rows`() throws {
        func words(_ records: [Record], limits: DestinationLedger.Limits = .standard) throws -> String? {
            try Sentence.notSeenOfPlaces(Self.day(records, limits: limits))?.text
        }
        func sampled(_ address: UInt8) throws -> Record {
            try Sessions.sampled(LedgerWords.address(address, .notCovered), from: 0)
        }
        #expect(try words([sampled(1), sampled(2)])
            == "Sight can't see the names of these addresses, or how much data moved.")
        #expect(try words([sampled(1)]) == "Sight can't see the name of this address, or how much data moved.")
        #expect(try words([sampled(1), sampled(2)], limits: Ledgers.limits(places: 1))
            == "Sight can't see the names of these addresses, or how much data moved.")
        #expect(try words([Sessions.sampled(Places.thisMac(5432), from: 0)])
            == "Sight can't see how much data moved.")
        let counted = try [1, 2].map { number in
            try Sessions.record(LedgerWords.address(number, .notCovered)).with {
                $0.coverage = ProviderCapabilities.sampling.coverage
                $0.coverage.bytes = .exact
            }
        }
        #expect(try words(counted) == "Sight can't see the names of these addresses.")
        #expect(try words(Array(counted.prefix(1))) == "Sight can't see the name of this address.")
        #expect(try words([Sessions.service("GitHub"), Sessions.record(LedgerWords.address(9))]) == nil)
        #expect(try words([]) == nil)
    }

    /// One connection a source did name or count makes the sentence untrue of a row above it.
    @Test func `nothing is said of a session some of whose connections were named and counted`() throws {
        let day = try Self.day([
            Sessions.sampled(LedgerWords.address(1, .notCovered), from: 0), Sessions.service("GitHub"),
        ])
        #expect(Sentence.notSeenOfPlaces(day) == nil)
    }
}
