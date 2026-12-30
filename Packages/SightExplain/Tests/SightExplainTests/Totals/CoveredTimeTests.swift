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
        /// A gap in the connection stream.
        case gap(Double, Double)
        /// A time in which looks left programs unread.
        case unread(Double, Double)
        /// A stretch seen only at looks, with no end while it goes on.
        case looks(Double, Double?)
        /// When another app's connection that was told of at looks was seen, with no stretch given.
        case sighted(Double, Double)
        /// The same of one that was worked out from other facts.
        case workedOut(Double, Double)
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

    /// Sight told of no connection between two looks.
    static let looks = [
        Case(what: "a day with looks in it", unseen: [.looks(50, 60)], mayHaveMissed: true),
        Case(what: "a day whose looks go on", unseen: [.looks(50, nil)], mayHaveMissed: true),
        Case(what: "a day whose looks go on from before it", unseen: [.looks(-20, nil)], mayHaveMissed: true),
        Case(what: "a day whose looks began before it", unseen: [.looks(-20, 1)], mayHaveMissed: true),
        Case(what: "a day whose looks were over before it", unseen: [.looks(-20, -10)], mayHaveMissed: false),
        Case(what: "a day whose looks were over as it began", unseen: [.looks(-20, 0)], mayHaveMissed: false),
        Case(what: "looks before a session", life: began(30), unseen: [.looks(0, 30)], mayHaveMissed: false),
        Case(what: "looks over a session's start", life: began(30), unseen: [.looks(0, 31)], mayHaveMissed: true),
        Case(what: "looks that go on into a session", life: began(30), unseen: [.looks(0, nil)], mayHaveMissed: true),
        Case(
            what: "looks from when a session was found gone",
            life: began(30, foundGone: 45), unseen: [.looks(45, nil)], mayHaveMissed: false
        ),
        Case(
            what: "looks in which a session was found gone",
            life: began(30, foundGone: 45), unseen: [.looks(44, nil)], mayHaveMissed: true
        ),
    ]

    /// A connection told of at looks proves that Sight was looking for as long as it was seen, whoever made it.
    static let sightings = [
        Case(what: "a connection seen at looks in the day", unseen: [.sighted(50, 60)], mayHaveMissed: true),
        Case(what: "one seen at a single look", unseen: [.sighted(50, 50)], mayHaveMissed: true),
        Case(what: "one seen at looks before the day", unseen: [.sighted(-20, -10)], mayHaveMissed: false),
        Case(what: "one seen at looks into the day", unseen: [.sighted(-20, 10)], mayHaveMissed: true),
        Case(what: "one seen before a session", life: began(30), unseen: [.sighted(10, 20)], mayHaveMissed: false),
        Case(
            what: "one seen at the look that found a session",
            life: began(30), unseen: [.sighted(30, 30)], mayHaveMissed: true
        ),
        Case(
            what: "one seen before a session and after it",
            life: began(30, foundGone: 45), unseen: [.sighted(10, 60)], mayHaveMissed: true
        ),
        Case(
            what: "one first seen at the look that found a session gone",
            life: began(30, foundGone: 45), unseen: [.sighted(45, 60)], mayHaveMissed: true
        ),
        Case(
            what: "one seen after a session was found gone",
            life: began(30, foundGone: 45), unseen: [.sighted(50, 60)], mayHaveMissed: false
        ),
        Case(what: "a connection only worked out", unseen: [.workedOut(50, 60)], mayHaveMissed: true),
    ]

    static let cases = days + sessions + alreadyRunning + looks + sightings + unread

    // MARK: The rule, and the two models that ask it

    @Test(arguments: cases)
    func `the rule`(_ row: Case) throws {
        let time = CoveredTime(dayStart: Clock.start, life: row.life)
        let inputs = try row.inputs(of: Actors.agent(ActorID(), session: SessionID()))
        #expect(time.mayHaveMissed(UnseenTime(inputs)) == row.mayHaveMissed)
        #expect(time.mayHaveMissed(UnseenTime(inputs.reversed())) == row.mayHaveMissed)
    }

    @Test(arguments: cases)
    func `the day's ledger says at least where the rule says so`(_ row: Case) throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let scope = row.life.map { LedgerScope(agent, life: $0) } ?? .wholeDay
        let day = try Ledgers.day(row.inputs(of: agent), scope: scope)
        #expect(day.coverage.mayHaveMissed == row.mayHaveMissed)
        // The plain connection's place, which another's may be listed beside.
        let entry = try #require(day.entries.first { $0.firstSeen == Clock.at(40) })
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

    /// The same over generated days, whose sessions began, were first seen and were found gone at any moment: whether
    /// something may have been missed, how many connections are the day's, and how much was sent, to the byte and as
    /// exactly. Each day is asked for as it ends, and up to an hour later, when what was read of it is behind.
    @Test func `the two models agree on every session of a generated day`() throws {
        var answers: Set<Bool> = []
        var amounts: Set<Bool> = []
        var behind: Set<Bool> = []
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            let inputs = day.calls.flatMap(\.self)
            let start = Clock.at(day.start)
            let end = inputs.compactMap(\.moment).max() ?? start
            let moment = end.addingTimeInterval([0, 60, 119, 120, 121, 3600][Int(seed % 6)])
            let today = ActorsToday(inputs, dayStart: start, at: moment)
            for scope in [.wholeDay] + day.scopes {
                var ledger = DestinationLedger(start: start, scope: scope)
                ledger.apply(inputs)
                let given = ledger.day(at: moment)
                let mine = given.coverage.mayHaveMissed
                let theirs = scope.life.map { today.mayHaveMissed(during: $0) } ?? today.mayHaveMissed
                #expect(mine == theirs, "seed \(seed)")
                answers.insert(mine)
                let sent = Sent(given)
                #expect(sent == Sent(today, in: scope, missed: theirs), "seed \(seed)")
                if scope == .wholeDay {
                    amounts.insert(sent.isExact)
                    #expect(given.coverage.isBehind == today.isBehind, "seed \(seed)")
                    behind.insert(today.isBehind)
                }
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(answers == [true, false] && amounts == [true, false], "the days reach only one of two answers")
            #expect(behind == [true, false], "every day is behind, or none is")
        }
    }

    /// How many connections a scope had and what they sent, as both models can say it: the number, or `nil` when it is
    /// not known, and whether it is exact.
    struct Sent: Equatable {
        let connections: Int
        let bytes: UInt64?
        let isExact: Bool

        /// As the scope's ledger says it, over every place it lists or not.
        init(_ day: LedgerDay) {
            connections = day.entries.reduce(0) { $0 + $1.connections.number }
                + day.rest.reduce(0) { $0 + $1.connections.number }
            switch LedgerAmount.sum(day.entries.map(\.bytes.sent) + day.rest.map(\.bytes.sent)) {
            case let .exact(bytes): (self.bytes, isExact) = (bytes, true)
            case let .atLeast(bytes): (self.bytes, isExact) = (bytes, false)
            case .notKnown: (bytes, isExact) = (nil, false)
            }
        }

        /// As the Agents list says it, over every row of the scope's.
        init(_ today: ActorsToday, in scope: LedgerScope, missed: Bool) {
            var sum = ConnectionSum(hasNames: true)
            for actor in today.actors where scope.holds(BurstKey.Subject(actor.subject)) {
                sum.add(actor.sum)
            }
            connections = sum.connections
            let sent = sum.missingSome(missed).bytesSent
            bytes = if case let .known(bytes) = sent.value {
                bytes
            } else {
                nil
            }
            isExact = sent.exact != nil
        }
    }

    // MARK: Where a day begins

    @Test func `a day begins at midnight, or when the activity was erased if that was later`() {
        for (erased, start) in [(nil as Double?, 0.0), (-50, 0), (0, 0), (40, 40)] {
            #expect(CoveredTime.dayStart(midnight: Clock.start, erased: erased.map(Clock.at)) == Clock.at(start))
        }
    }

    /// Sight first saw the session already running at 30, and what it did before is not known, unless the activity was
    /// erased at that moment and there is no before. So a session's ledger is given the day's start, never its own.
    @Test func `a session's ledger begins with the day, never with the session`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let scope = LedgerScope(agent, life: Self.seen(since: 30))
        let inputs = try Case(what: "", mayHaveMissed: true).inputs(of: agent)
        for (erased, connections) in [(nil as Double?, LedgerCounted(1, isExact: false)), (30, .exact(1))] {
            let start = CoveredTime.dayStart(midnight: Clock.start, erased: erased.map(Clock.at))
            var ledger = DestinationLedger(start: start, scope: scope)
            ledger.apply(inputs)
            #expect(try Ledgers.only(ledger.day).connections == connections)
            let totals = ActorsToday(inputs, dayStart: start).totals(of: agent, during: Self.seen(since: 30))
            #expect((totals?.sent.exact == 100) == connections.isExact)
        }
    }

    /// Erasing is the person's own act: the day then speaks of the time since, and says nothing of what was before it
    /// but that it was erased, not even that something may have been missed.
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
            let summary = LedgerSummary(ledger.day, source: .exact, beganAtErase: true, context: LedgerWords.context)
            #expect(summary?.notes.map(\.text)
                == ["You erased the activity at 12:01\u{202F}AM, so nothing from before then is here."])
        }
        let today = ActorsToday(before.filter(\.isGap) + after, dayStart: start)
        #expect(today.actor(agent)?.totals.sent.exact == 100)
        #expect(today.totals(of: agent, during: Self.seen(since: 30))?.sent.exact == 100)
    }
}

extension CoveredTimeTests {
    /// Nothing says whose connections a look at its cap did not read, so it may have been anybody's.
    static let unread = [
        Case(what: "a day in which programs went unread", unseen: [.unread(50, 60)], mayHaveMissed: true),
        Case(
            what: "programs unread before a session",
            life: began(30), unseen: [.unread(10, 30)], mayHaveMissed: false
        ),
        Case(what: "programs unread into a session", life: began(30), unseen: [.unread(10, 31)], mayHaveMissed: true),
        Case(
            what: "a session between two such times that a page tells as one",
            life: began(30, foundGone: 45), unseen: [.unread(10, 20), .unread(50, 60)], mayHaveMissed: false
        ),
    ]
}

private extension CoveredTimeTests.Case {
    /// What went unseen, with one plain connection of this subject's, first seen at 40.
    func inputs(of subject: Subject) throws -> [BurstGrouper.Input] {
        let plain = try Record(subject, Places.service("svc-a")).with { ($0.firstSeen, $0.end) = (40, 41) }.input
        return try [plain] + unseen.map { unseen in
            switch unseen {
            case let .gap(from, to):
                try Marks.gap(from, to)
            case let .unread(from, to):
                try Marks.gap(from, to, .lookLimited, stream: .processes)
            case let .looks(from, to):
                try .lookedOnly(Marks.looks(from, to))
            case let .sighted(from, to):
                try Record(Actors.app("app-b"), Places.service("svc-b")).with {
                    ($0.firstSeen, $0.end) = (from, to)
                    ($0.coverage, $0.interval) = (Record.coverage(existence: .sampled), .seconds(5))
                }.input
            case let .workedOut(from, to):
                try Record(Actors.app("app-b"), Places.service("svc-b")).with {
                    ($0.firstSeen, $0.end) = (from, to)
                    $0.coverage = Record.coverage(existence: .inferred)
                }.input
            }
        }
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
