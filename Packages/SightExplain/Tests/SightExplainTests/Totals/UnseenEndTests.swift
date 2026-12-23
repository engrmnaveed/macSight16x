// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Which day a connection is in when nobody saw it end (views.md §15.1), in the day's ledger and in the Agents list
/// alike. An end that was not seen is only when the connection was found gone, which may be hours after it was over.
struct UnseenEndTests {
    /// A connection made the evening before, in seconds from midnight.
    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        let lastSeen: Double
        let end: Double
        var endIsExact = false
        /// When the day began: at midnight, or at an erase after it.
        var start = 0.0
        /// The latest moment it is known to have been open.
        let knownOpen: Double
        let isInDay: Bool

        var testDescription: String {
            what
        }

        func record(to service: String = "svc-a") throws -> Record {
            try Record(Actors.app("app-a"), Places.service(service)).with {
                $0.firstSeen = evening
                $0.lastSeen = lastSeen
                $0.end = end
                $0.endIsExact = endIsExact
                $0.bytes = .unknown(.notReported)
            }
        }
    }

    static let evening = -7200.0
    static let quit = -300.0
    static let erase = 3600.0
    static let morning = 28800.0

    static let night = Case(
        what: "last seen as Sight quit, found gone in the morning",
        lastSeen: quit, end: morning, knownOpen: quit, isInDay: false
    )

    static let cases = [
        night,
        Case(
            what: "last seen at a look before midnight, gone at the next",
            lastSeen: -2, end: 3, knownOpen: -2, isInDay: false
        ),
        Case(what: "last seen as the day began", lastSeen: 0, end: morning, knownOpen: 0, isInDay: true),
        Case(what: "last seen in the day, then lost", lastSeen: 7200, end: morning, knownOpen: 7200, isInDay: true),
        Case(
            what: "quiet since the evening, and seen to end in the day",
            lastSeen: quit, end: 5, endIsExact: true, knownOpen: 5, isInDay: true
        ),
        Case(
            what: "seen to end before the day",
            lastSeen: quit, end: -10, endIsExact: true, knownOpen: -10, isInDay: false
        ),
        Case(what: "found gone before the day", lastSeen: quit, end: -10, knownOpen: quit, isInDay: false),
        Case(
            what: "last seen between midnight and an erase",
            lastSeen: 1800, end: morning, start: erase, knownOpen: 1800, isInDay: false
        ),
        Case(
            what: "last seen as the activity was erased",
            lastSeen: erase, end: morning, start: erase, knownOpen: erase, isInDay: true
        ),
    ]

    /// How many places the day's ledger has, and how many actors the Agents list counts.
    private static func counted(_ inputs: [BurstGrouper.Input], start: Double) -> [Int] {
        [
            Ledgers.day(inputs, start: start).entries.count,
            ActorsToday(inputs, dayStart: Clock.at(start)).actors.count,
        ]
    }

    @Test(arguments: cases)
    func `it is known to have been open until its last sighting, or until its end was seen`(_ row: Case) throws {
        let record = try row.record()
        #expect(try record.activity().lastKnownOpen == Clock.at(row.knownOpen))
        #expect(try record.open(at: row.lastSeen).activity().lastKnownOpen == Clock.at(row.lastSeen))
    }

    /// Told of once it is over, as one read back in the morning is, or followed from when it was open.
    @Test(arguments: cases)
    func `a connection is in the day only if it was last known to be open in it`(_ row: Case) throws {
        let record = try row.record()
        let ended = try record.input
        let expected = row.isInDay ? 1 : 0
        #expect(Self.counted([ended], start: row.start) == [expected, expected])

        let open = try record.open(at: min(row.lastSeen, Self.quit)).input
        #expect(Self.counted([open], start: row.start) == [1, 1], "it may still be open")
        #expect(Self.counted([open, ended], start: row.start) == [expected, expected])
        var ledger = DestinationLedger(start: Clock.at(row.start))
        ledger.apply([open])
        ledger.apply([ended])
        #expect(ledger.day.entries.count == expected)
    }

    /// A source that is told of every change never says only that a connection is still open, so the last it told of
    /// this one is from the evening. Sight was there until 9:00 AM, so the connection was open until then, and the
    /// record that ends it has to give that moment, the start of the gap, as its last sighting.
    ///
    /// Given the evening's sighting instead, both leave out a connection that was open in the day. They claim nothing
    /// false: the gap makes every total the least there may have been.
    @Test func `a quiet connection lost in a gap was open until the gap`() throws {
        let gap = try Marks.gap(32400, 33000, .notRunning)
        let quiet = try Case(what: "", lastSeen: 32400, end: 33000, knownOpen: 32400, isInDay: true).record()
        let open = try quiet.open(at: Self.evening).input
        #expect(Self.counted([open], start: 0) == [1, 1])
        #expect(try Self.counted([open, gap, quiet.input], start: 0) == [1, 1])

        let short = try [open, gap, quiet.with { $0.lastSeen = Self.evening }.input]
        #expect(Self.counted(short, start: 0) == [0, 0])
        #expect(Ledgers.day(short, start: 0).coverage.mayHaveMissed && ActorsToday(short).mayHaveMissed)
    }

    /// The record that ends a connection can know less of when it was seen than one before it did.
    @Test func `what an earlier record knew is not lost`() throws {
        let record = try Self.night.record()
        #expect(try Self.counted([record.open(at: 1800).input, record.input], start: 0) == [1, 1])
    }

    // MARK: After a night without Sight

    /// Sight quits at 11:55 PM with three connections open and runs again at 8:00 AM. It saw none of them today, so
    /// neither the day's sentence nor the Agents list says that it did, and what it may have missed is said.
    @Test func `after a night without Sight the evening's connections are not today's`() throws {
        let gap = try Marks.gap(Self.quit, Self.morning, .notRunning)
        let old = try ["svc-a", "svc-b", "svc-c"].map { try Self.night.record(to: $0) }
        let summary = try LedgerWords.summary(old, and: [gap], source: .exact)
        #expect(summary.headline?.text == "Sight has seen nothing go online today.")
        #expect(summary.notes.map(\.text) == [
            "Sight wasn't running from 12:00\u{202F}AM to 8:00\u{202F}AM, so any connections made then may not be "
                + "counted.",
        ])
        let inputs = try old.map { try $0.input } + [gap]
        #expect(ActorsToday(inputs).appsSummary == nil)

        let new = try Record(old[0].subject, Places.service("svc-a")).with {
            ($0.firstSeen, $0.end) = (Self.morning + 60, Self.morning + 70)
        }
        let day = try LedgerWords.summary(old + [new], and: [gap], source: .exact)
        #expect(day.headline?.text == "Sight saw this Mac talk to 1 service today.")
        let apps = try #require(ActorsToday(inputs + [new.input]).appsSummary)
        #expect(apps.totals.services.value == .known(1) && apps.totals.services.coverage == .sampled)
    }

    /// An agent left at work in the evening, its session still going on in the morning.
    @Test func `a session's evening is not its morning`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let old = try Self.night.record().with { $0.subject = agent }.input
        let gap = try Marks.gap(Self.quit, Self.morning, .notRunning)
        let life = LedgerScope.Life(start: .began(Clock.at(Self.evening)))
        let scope = LedgerScope(agent, life: life)
        #expect(Ledgers.day([old, gap], scope: scope).entries.isEmpty)
        #expect(ActorsToday([old, gap]).totals(of: agent, during: life) == nil)
    }
}
