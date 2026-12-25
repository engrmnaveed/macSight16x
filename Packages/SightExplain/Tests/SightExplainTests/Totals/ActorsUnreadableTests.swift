// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A day of which some could not be read (`DayTelling.unreadable`), as the Agents list, Glance and a session's page
/// have it. No input says whose the missing ones were or when, so every total is the least there may have been: as on
/// Network and Activity (`LedgerSummaryReadThroughTests`, `TimelineSummaryTests`).
struct ActorsUnreadableTests {
    static let line = "Some of what Sight stored today couldn't be read, so there may have been more connections than "
        + "it shows."

    @Test(arguments: [false, true])
    func `no total of the day is whole where some could not be read`(hasUnreadable: Bool) throws {
        let agent = try Sessions.claudeCode()
        let app = try Actors.app("app-a")
        var ledger = ActorsLedger(dayStart: Clock.start)
        ledger.hasUnreadable = hasUnreadable
        try ledger.apply(
            [Sessions.service("GitHub").input, Record(app, Places.service("svc-a")).input, Marks.watermark(3000)],
            treatedAsBrowsers: []
        )
        let today = ActorsToday(ledger, connections: AgentsReading.knowsAll, at: Clock.at(3000))
        // A session that began in the day, was watched all along and is over before now is no exception.
        let life = LedgerScope.Life(start: .began(Clock.at(1)), foundGone: Clock.at(2900))
        let services = try [
            #require(today.actor(app)).totals.services, #require(today.totals(of: agent, during: life)).services,
            #require(today.appsSummary).totals.services,
        ]
        for figure in services {
            #expect(figure.said?.number == 1 && figure.said?.isWhole == !hasUnreadable)
        }
        #expect(today.mayHaveMissed == hasUnreadable && today.mayHaveMissed(during: life) == hasUnreadable)
    }

    /// The row in the list and the page it opens are read apart, and say one thing.
    @Test(arguments: [false, true])
    func `a session's page says that some could not be read, and its row counts as it does`(
        hasUnreadable: Bool
    ) throws {
        let reading = try AgentSessionReadingTests.reading([Sessions.service("GitHub")], hasUnreadable: hasUnreadable)
        let day = reading.day(at: Clock.at(3000))
        #expect(day.coverage.mayHaveMissed == hasUnreadable)
        #expect(Sentence.sessionNotice(day, source: .exact, context: Sessions.context)?.text
            == (hasUnreadable ? Self.line : nil))
        let row = try #require(ListedDay(reading, at: Clock.at(3000)).runs.first?.totals)
        let page = try SessionSummary(
            day,
            of: reading.session.subject,
            commands: Figure(notKnown: .notCovered),
            knowing: reading.knowledge(of: day)
        )
        #expect(row.services == page.services && row.sent == page.sent)
        #expect(row.services.said?.isWhole == !hasUnreadable)
    }
}
