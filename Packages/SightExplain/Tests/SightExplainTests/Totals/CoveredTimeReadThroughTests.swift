// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Whether the connection stream was read as far as the moment a total is said at, by the one rule for it: asked of
/// the rule, and through the day's ledger, whose totals are lower bounds where it was not.
struct CoveredTimeReadThroughTests {
    /// How far the stream was read, when the total is said, and what follows. Seconds from the day's start.
    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        /// A session's life, or `nil` for the day's own totals.
        var life: LedgerScope.Life?
        /// How far the stream was read, or why that is not known.
        let read: Observed<Double>
        let moment: Double
        let isBehind: Bool

        var testDescription: String {
            what
        }

        var readThrough: Observed<Date> {
            switch read {
            case let .known(seconds): .known(Clock.at(seconds))
            case let .unknown(reason): .unknown(reason)
            }
        }
    }

    static let days = [
        Case(what: "read up to the moment", read: .known(1000), moment: 1000, isBehind: false),
        Case(what: "read past the moment", read: .known(1100), moment: 1000, isBehind: false),
        Case(what: "read a tick of the pages less far", read: .known(940), moment: 1000, isBehind: false),
        Case(what: "read a tick less far, and the tick came late", read: .known(939), moment: 1000, isBehind: false),
        Case(what: "a quiet store just before it writes again", read: .known(935), moment: 1000, isBehind: false),
        Case(what: "read a second less than two ticks less far", read: .known(881), moment: 1000, isBehind: false),
        Case(what: "read two ticks less far", read: .known(880), moment: 1000, isBehind: false),
        Case(what: "read two ticks and a second less far", read: .known(879), moment: 1000, isBehind: true),
        Case(what: "read through the day's first minute alone", read: .known(60), moment: 36120, isBehind: true),
        Case(what: "never read", read: .unknown(.notReported), moment: 1000, isBehind: true),
        Case(what: "not covered", read: .unknown(.notCovered), moment: 1000, isBehind: true),
        Case(what: "never read, a second into the day", read: .unknown(.notReported), moment: 1, isBehind: true),
        Case(what: "never read, as the day begins", read: .unknown(.notReported), moment: 0, isBehind: false),
        Case(what: "read until just before the day", read: .known(-20), moment: 30, isBehind: false),
        Case(what: "read until an hour before the day", read: .known(-3600), moment: 30, isBehind: true),
    ]

    static let sessions = [
        Case(
            what: "a session that goes on, read less far", life: CoveredTimeTests.began(30),
            read: .known(100), moment: 1000, isBehind: true
        ),
        Case(
            what: "a session found gone, read until then", life: CoveredTimeTests.began(30, foundGone: 500),
            read: .known(500), moment: 5000, isBehind: false
        ),
        Case(
            what: "a session found gone, read until two ticks before",
            life: CoveredTimeTests.began(30, foundGone: 500), read: .known(380), moment: 5000, isBehind: false
        ),
        Case(
            what: "a session found gone, read less far than that",
            life: CoveredTimeTests.began(30, foundGone: 500), read: .known(379), moment: 5000, isBehind: true
        ),
        Case(
            what: "a session found gone after the moment", life: CoveredTimeTests.began(30, foundGone: 5000),
            read: .known(1000), moment: 1000, isBehind: false
        ),
        Case(
            what: "a session that began at the moment", life: CoveredTimeTests.began(1000),
            read: .unknown(.notReported), moment: 1000, isBehind: false
        ),
        Case(
            what: "a session from before the day, never read", life: CoveredTimeTests.seen(since: -90),
            read: .unknown(.notReported), moment: 1000, isBehind: true
        ),
    ]

    static let cases = days + sessions

    @Test(arguments: cases)
    func `the rule`(_ row: Case) {
        let time = CoveredTime(dayStart: Clock.start, life: row.life)
        #expect(time.isBehind(readThrough: row.readThrough, at: Clock.at(row.moment)) == row.isBehind)
    }

    @Test(arguments: cases)
    func `the day's ledger says at least where the stream was read less far`(_ row: Case) throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        var ledger = DestinationLedger(
            start: Clock.start, scope: row.life.map { LedgerScope(agent, life: $0) } ?? .wholeDay
        )
        try ledger.apply([
            Record(agent, Places.service("svc-a")).with { ($0.firstSeen, $0.end) = (0, 1) }.input,
            .watermark(Watermark(
                connections: row.readThrough, processes: .unknown(.notReported), now: Clock.at(row.moment)
            )),
        ])
        let day = ledger.day(at: Clock.at(row.moment))
        #expect(day.coverage.isBehind == row.isBehind && day.coverage.mayHaveMissed == row.isBehind)
        #expect(day.coverage.countsEveryConnection == !row.isBehind)
        let entry = try Ledgers.only(day)
        #expect(entry.connections == LedgerCounted(1, isExact: !row.isBehind))
        #expect(entry.bytes.sent == (row.isBehind ? .atLeast(100) : .exact(100)))
    }

    /// The moment is the reader's own, and never what a watermark says of now: a source that has stopped says nothing
    /// new, and the day goes on all the same.
    @Test func `a source that says nothing more falls behind as the day goes on`() throws {
        var ledger = DestinationLedger(start: Clock.start)
        try ledger.apply([Record(Actors.app("app-a"), Places.service("svc-a")).input, Marks.watermark(100)])
        #expect([100.0, 161, 220, 221, 7200].map { ledger.day(at: Clock.at($0)).coverage.isBehind }
            == [false, false, false, true, true])
        ledger.apply([Marks.watermark(7200)])
        #expect(!ledger.day(at: Clock.at(7200)).coverage.isBehind)
    }

    @Test func `the places past those listed are at least too`() throws {
        let records = try (0 ..< 3).map { try Record(Actors.app("app-a"), Places.service("svc-\($0)")) }
        var ledger = DestinationLedger(start: Clock.start, limits: Ledgers.limits(places: 1))
        try ledger.apply(records.map { try $0.input } + [Marks.watermark(100)])
        for (moment, isExact) in [(100.0, true), (7200, false)] {
            let rest = try #require(ledger.day(at: Clock.at(moment)).rest.first)
            #expect(rest.places == LedgerCounted(2, isExact: isExact))
            #expect(rest.connections == LedgerCounted(2, isExact: isExact))
        }
    }
}
