// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The day Sight first runs on a Mac: what was before it is said to be missing, by both models of a day's totals.
struct FirstRunTests {
    /// 2:00 PM of the day that begins at `Clock.start`.
    static let afternoon = 50400.0

    @Test func `only the day of the first run has a gap before it, and none after an erase`() {
        func gap(_ firstRun: Double, erased: Double? = nil) -> ObservationGap? {
            .beforeFirstRun(dayStart: Clock.start, firstRun: Clock.at(firstRun), erased: erased.map(Clock.at))
        }
        let expected = ObservationGap(from: Clock.start, to: Clock.at(Self.afternoon), reason: .notRunning)
        #expect(expected != nil && gap(Self.afternoon) == expected)
        #expect(gap(0) == nil && gap(-1) == nil && gap(-86400) == nil)
        // Whenever the activity was erased: before this first known run, after it, or on an earlier day.
        for erased in [Self.afternoon - 60, Self.afternoon + 60, -86400] {
            #expect(gap(Self.afternoon, erased: erased) == nil)
        }
    }

    /// Two places reached after the first run, and what the day and a session of that afternoon say.
    @Test func `the first day says what Sight saw, and since when it ran`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let before = try #require(ObservationGap.beforeFirstRun(
            dayStart: Clock.start, firstRun: Clock.at(Self.afternoon), erased: nil
        ))
        let records = try ["svc-a", "svc-b"].map { key in
            try Record(agent, Places.service(key)).with {
                ($0.firstSeen, $0.end) = (Self.afternoon + 100, Self.afternoon + 101)
            }
        }
        let inputs = try records.map { try $0.input } + [.gap(StreamGap(stream: .connections, gap: before))]

        let day = Ledgers.day(inputs)
        #expect(day.entries.count == 2 && day.entries.allSatisfy { $0.connections == .atLeast(1) })
        let summary = try #require(LedgerSummary(day, source: .exact, context: LedgerWords.context))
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
