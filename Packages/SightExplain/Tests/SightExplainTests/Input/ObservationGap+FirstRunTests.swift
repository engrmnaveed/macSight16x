// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The day Sight first runs on a Mac: what was before it is said to be missing, by both models of a day's totals.
struct FirstRunTests {
    /// 2:00 PM of the day that begins at `Clock.start`.
    static let afternoon = 50400.0

    /// When the first run still known began and when the activity was erased, in seconds from midnight, and from when
    /// to when the day has a gap.
    struct Case: Sendable, CustomTestStringConvertible {
        let what: String
        let firstRun: Double
        var erased: Double?
        /// From when until the first run, or `nil` for no gap.
        let gapFrom: Double?

        var testDescription: String {
            what
        }
    }

    /// As long after an erase as a run may begin and still be the one the erase began.
    static let allowance = ObservationGap.runAfterErase

    static let neverErased = [
        Case(what: "the first run in the day", firstRun: afternoon, gapFrom: 0),
        // The minute that a run may take to begin after an erase is an erase's alone.
        Case(what: "the first run half a minute into the day", firstRun: 30, gapFrom: 0),
        Case(what: "the first run as the day began", firstRun: 0, gapFrom: nil),
        Case(what: "the first run the day before", firstRun: -1, gapFrom: nil),
    ]

    /// After an erase the first run still known is the first since, and no run may have followed the erase for hours.
    static let erased = [
        Case(what: "erased while Sight ran", firstRun: afternoon, erased: afternoon + 600, gapFrom: nil),
        Case(what: "erased, and run on from then", firstRun: afternoon, erased: afternoon, gapFrom: nil),
        Case(what: "a run a minute after", firstRun: afternoon, erased: afternoon - allowance, gapFrom: nil),
        Case(
            what: "a run just past a minute after",
            firstRun: afternoon, erased: afternoon - allowance - 0.5, gapFrom: afternoon - allowance - 0.5
        ),
        Case(what: "erased early, and no run for hours", firstRun: afternoon, erased: 3600, gapFrom: 3600),
        Case(what: "erased the day before, and no run since", firstRun: afternoon, erased: -3600, gapFrom: 0),
        Case(what: "erased a month before, and no run since", firstRun: afternoon, erased: -2_592_000, gapFrom: 0),
        Case(what: "erased just before midnight, run just after", firstRun: 20, erased: -30, gapFrom: nil),
        Case(what: "erased the day before, and run then", firstRun: -1800, erased: -3600, gapFrom: nil),
    ]

    @Test(arguments: neverErased + erased)
    func `the time before the first run still known is a gap, from the day's start or the erase`(_ row: Case) {
        let gap = ObservationGap.beforeFirstRun(
            midnight: Clock.start, firstRun: Clock.at(row.firstRun), erased: row.erased.map(Clock.at)
        )
        #expect(gap == row.gapFrom.flatMap {
            ObservationGap(from: Clock.at($0), to: Clock.at(row.firstRun), reason: .notRunning)
        })
        #expect((gap == nil) == (row.gapFrom == nil))
    }

    /// The day after an erase that no run followed, through both models: it began at midnight, and Sight did not run
    /// until the afternoon. One that ran on from the erase reads whole.
    @Test(arguments: [(-3600.0, false), (afternoon, true)])
    func `a day says what an erase and no run left out`(erased: Double, isWhole: Bool) throws {
        let app = try Actors.app("app-a")
        let start = CoveredTime.dayStart(midnight: Clock.start, erased: Clock.at(erased))
        let gap = ObservationGap.beforeFirstRun(
            midnight: Clock.start, firstRun: Clock.at(Self.afternoon), erased: Clock.at(erased)
        )
        let inputs = try [Record(app, Places.service("svc-a")).with {
            ($0.firstSeen, $0.end) = (Self.afternoon + 100, Self.afternoon + 101)
        }.input] + [gap].compactMap(\.self).map { .gap(StreamGap(stream: .connections, gap: $0)) }
        var ledger = DestinationLedger(start: start)
        ledger.apply(inputs)
        #expect(ledger.day.coverage.countsEveryConnection == isWhole)
        #expect(try Ledgers.only(ledger.day).connections == LedgerCounted(1, isExact: isWhole))
        let totals = try #require(ActorsToday(inputs, dayStart: start).actor(app)?.totals)
        #expect((totals.services.exact == 1) == isWhole)
    }

    /// Two places reached after the first run, and what the day and a session of that afternoon say.
    @Test func `the first day says what Sight saw, and since when it ran`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let before = try #require(ObservationGap.beforeFirstRun(
            midnight: Clock.start, firstRun: Clock.at(Self.afternoon), erased: nil
        ))
        let records = try ["svc-a", "svc-b"].map { key in
            try Record(agent, Places.service(key)).with {
                ($0.firstSeen, $0.end) = (Self.afternoon + 100, Self.afternoon + 101)
            }
        }
        let inputs = try records.map { try $0.input } + [.gap(StreamGap(stream: .connections, gap: before))]

        let day = Ledgers.day(inputs)
        #expect(day.entries.count == 2 && day.entries.allSatisfy { $0.connections == .atLeast(1) })
        let summary = try #require(
            LedgerSummary(day, source: .exact, beganAtErase: false, context: LedgerWords.context)
        )
        #expect(summary.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(summary.notes.map(\.text) == [
            "Sight wasn't running from 12:00\u{202F}AM to 2:00\u{202F}PM, so any connections made then may not be "
                + "counted.",
        ])

        // A session that began since is whole, and one that Sight found running when it first ran is not.
        let today = ActorsToday(inputs)
        #expect(today.actor(agent)?.totals.services.exact == nil)
        for (start, isWhole) in [
            (AgentRun.Start.began(Clock.at(Self.afternoon + 50)), true),
            (.seenSince(Clock.at(Self.afternoon)), false),
        ] {
            let life = LedgerScope.Life(start: start)
            #expect((today.totals(of: agent, during: life)?.services.exact == 2) == isWhole)
            #expect(Ledgers.day(inputs, scope: LedgerScope(agent, life: life)).coverage.mayHaveMissed == !isWhole)
        }
    }
}
