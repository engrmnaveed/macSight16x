// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The one rule for whether Sight may have missed a connection in the time some totals speak of, asked of the rule and
/// through each of the two models that say totals: the day's ledger and the Agents list's. One table for the three, so
/// that the two can never answer differently.
struct CoveredTimeTests {
    /// A time, what went unseen, and what follows. Seconds from the day's start.
    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        /// A session's life, or `nil` for the day's own totals.
        var life: LedgerScope.Life?
        var unseen: [Unseen] = []
        let mayHaveMissed: Bool

        var testDescription: String {
            what
        }
    }

    enum Unseen {
        case gap(Double, Double)
    }

    static func began(_ start: Double, foundGone: Double? = nil) -> LedgerScope.Life {
        LedgerScope.Life(start: .began(Clock.at(start)), foundGone: foundGone.map(Clock.at))
    }

    static func seen(since start: Double, foundGone: Double? = nil) -> LedgerScope.Life {
        LedgerScope.Life(start: .seenSince(Clock.at(start)), foundGone: foundGone.map(Clock.at))
    }

    static let days = [
        Case(what: "a day with no gap", mayHaveMissed: false),
        Case(what: "a day with a gap in it", unseen: [.gap(50, 60)], mayHaveMissed: true),
        Case(what: "a day with a gap from its start", unseen: [.gap(0, 10)], mayHaveMissed: true),
        Case(what: "a day whose gap ended before it", unseen: [.gap(-20, -10)], mayHaveMissed: false),
        Case(what: "a day whose gap ended as it began", unseen: [.gap(-20, 0)], mayHaveMissed: false),
        Case(what: "a day whose gap began before it", unseen: [.gap(-20, 1)], mayHaveMissed: true),
    ]

    static let sessions = [
        Case(what: "a session with no gap", life: began(30), mayHaveMissed: false),
        Case(what: "a gap in a session", life: began(30), unseen: [.gap(50, 60)], mayHaveMissed: true),
        Case(what: "a gap before a session", life: began(30), unseen: [.gap(10, 20)], mayHaveMissed: false),
        Case(what: "a gap up to a session's start", life: began(30), unseen: [.gap(10, 30)], mayHaveMissed: false),
        Case(what: "a gap over a session's start", life: began(30), unseen: [.gap(10, 31)], mayHaveMissed: true),
        Case(
            what: "a gap after a session was found gone",
            life: began(30, foundGone: 45), unseen: [.gap(50, 60)], mayHaveMissed: false
        ),
        Case(
            what: "a gap from when a session was found gone",
            life: began(30, foundGone: 45), unseen: [.gap(45, 60)], mayHaveMissed: false
        ),
        Case(
            what: "a gap in which a session was found gone",
            life: began(30, foundGone: 55), unseen: [.gap(50, 60)], mayHaveMissed: true
        ),
        Case(
            what: "gaps on both sides of a session",
            life: began(30, foundGone: 45), unseen: [.gap(10, 20), .gap(50, 60)], mayHaveMissed: false
        ),
        Case(what: "a session from before the day", life: began(-90), mayHaveMissed: false),
        Case(
            what: "a session from before the day, and a gap then",
            life: began(-90), unseen: [.gap(-80, -70), .gap(-20, 0)], mayHaveMissed: false
        ),
        Case(
            what: "a session from before the day, and a gap in the day",
            life: began(-90), unseen: [.gap(10, 20)], mayHaveMissed: true
        ),
    ]

    /// Sight first saw these already running.
    static let alreadyRunning = [
        Case(what: "a session first seen in the day", life: seen(since: 30), mayHaveMissed: true),
        Case(what: "one found gone since", life: seen(since: 30, foundGone: 45), mayHaveMissed: true),
        Case(what: "a session first seen as the day began", life: seen(since: 0), mayHaveMissed: false),
        Case(what: "a session first seen before the day", life: seen(since: -90), mayHaveMissed: false),
        Case(
            what: "one first seen before the day, and a gap then",
            life: seen(since: -90), unseen: [.gap(-80, -70)], mayHaveMissed: false
        ),
        Case(
            what: "one first seen before the day, and a gap in the day",
            life: seen(since: -90), unseen: [.gap(10, 20)], mayHaveMissed: true
        ),
    ]

    static let cases = days + sessions + alreadyRunning

    // MARK: The rule, and the two models that ask it

    @Test(arguments: cases)
    func `the rule`(_ row: Case) throws {
        let time = CoveredTime(dayStart: Clock.start, life: row.life)
        #expect(try time.mayHaveMissed(gaps: row.gaps) == row.mayHaveMissed)
    }

    @Test(arguments: cases)
    func `the day's ledger says at least where the rule says so`(_ row: Case) throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let scope = row.life.map { LedgerScope(agent, life: $0) } ?? .wholeDay
        let day = try Ledgers.day(row.inputs(of: agent), scope: scope)
        #expect(day.coverage.mayHaveMissed == row.mayHaveMissed)
        let entry = try Ledgers.only(day)
        #expect(entry.connections == LedgerCounted(1, isExact: !row.mayHaveMissed))
        #expect(entry.bytes.sent == (row.mayHaveMissed ? .atLeast(100) : .exact(100)))
    }

    @Test(arguments: cases)
    func `the Agents list says at least where the rule says so`(_ row: Case) throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let today = try ActorsToday(row.inputs(of: agent))
        let totals = try #require(row.life.map { today.totals(of: agent, during: $0) } ?? today.actor(agent)?.totals)
        #expect(totals.services.value == .known(1) && (totals.services.exact != nil) == !row.mayHaveMissed)
        #expect(totals.sent.value == .known(100) && (totals.sent.exact != nil) == !row.mayHaveMissed)
    }

    /// The same over generated days, whose sessions began, were first seen and were found gone at any moment.
    @Test func `the two models agree on every session of a generated day`() throws {
        var answers: Set<Bool> = []
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            let inputs = day.calls.flatMap(\.self)
            let start = Clock.at(day.start)
            let today = ActorsToday(inputs, dayStart: start)
            for scope in [.wholeDay] + day.scopes {
                var ledger = DestinationLedger(start: start, scope: scope)
                ledger.apply(inputs)
                let mine = ledger.day.coverage.mayHaveMissed
                let theirs = scope.life.map { today.mayHaveMissed(during: $0) } ?? today.mayHaveMissed
                #expect(mine == theirs, "seed \(seed)")
                answers.insert(mine)
            }
        }
        #expect(answers == [true, false])
    }

    // MARK: Where a day begins

    @Test func `a day begins at midnight, or when the activity was erased if that was later`() {
        for (erased, start) in [(nil as Double?, 0.0), (-50, 0), (0, 0), (40, 40)] {
            #expect(CoveredTime.dayStart(midnight: Clock.start, erased: erased.map(Clock.at)) == Clock.at(start))
        }
    }

    /// Erasing is the person's own act: the day then speaks of the time since, and says nothing of what was before it,
    /// not even that something may have been missed.
    @Test func `a day after an erase says nothing of the time before it`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let start = CoveredTime.dayStart(midnight: Clock.start, erased: Clock.at(100))
        let before = try [
            Marks.gap(0, 20, .notRunning), Marks.gap(90, 100),
            Record(agent, Places.host("before.example")).with { ($0.firstSeen, $0.end) = (60, 70) }.input,
        ]
        let after = try [
            Record(agent, Places.service("svc-a")).with { ($0.firstSeen, $0.end) = (110, 120) }.input,
            Marks.watermark(130),
        ]
        // The session was already running when Sight first saw it, before the erase.
        for scope in [LedgerScope.wholeDay, LedgerScope(agent, life: Self.seen(since: 30))] {
            var ledger = DestinationLedger(start: start, scope: scope)
            ledger.apply(before + after)
            #expect(ledger.day.coverage.countsEveryConnection && ledger.day.coverage.gaps.isEmpty)
            #expect(try Ledgers.only(ledger.day).connections == .exact(1))
            guard scope == .wholeDay else { continue }
            let summary = try #require(LedgerSummary(ledger.day, source: .exact, context: LedgerWords.context))
            #expect(summary.notes.isEmpty)
        }
        let today = ActorsToday(before.filter(\.isGap) + after, dayStart: start)
        #expect(today.actor(agent)?.totals.sent.exact == 100)
        #expect(today.totals(of: agent, during: Self.seen(since: 30))?.sent.exact == 100)
    }
}

private extension CoveredTimeTests.Case {
    /// The gaps in the connection stream.
    var gaps: [ObservationGap] {
        get throws {
            try unseen.map { unseen in
                switch unseen {
                case let .gap(from, to):
                    try #require(ObservationGap(from: Clock.at(from), to: Clock.at(to), reason: .fellBehind))
                }
            }
        }
    }

    /// What went unseen, with one plain connection of this subject's.
    func inputs(of subject: Subject) throws -> [BurstGrouper.Input] {
        try [Record(subject, Places.service("svc-a")).with { ($0.firstSeen, $0.end) = (40, 41) }.input]
            + gaps.map { .gap(StreamGap(stream: .connections, gap: $0)) }
    }
}

private extension BurstGrouper.Input {
    var isGap: Bool {
        if case .gap = self {
            true
        } else {
            false
        }
    }
}
