// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import Testing

// Rule 2 (decision #60 c), the edges of the clock: evidence older than the first sighting is not counted from before it
// (review G7, the mutation that counted from the evidence), and a moment dated after "now" is taken as at now (review
// G2). Times are seconds after `SessionFixture.start`.

@Suite("When a session is idle, at the edges of the clock")
struct SessionIdleClockTests {
    typealias Row = SessionIdleRuleTests.Row

    static let five = SessionIdleRuleTests.five

    static let rows: [Row] = [
        // Evidence older than the first sighting is not counted from before it.
        Row(
            name: "a connection older than the first sighting does not start the quiet before it",
            covered: [.process, .connection],
            connection: 100,
            firstSeen: 500,
            now: 700,
            idleness: .notIdle(quietSince: 500)
        ),
        Row(
            name: "a connection older than the first sighting, then five minutes and a second after the sighting",
            covered: [.process, .connection],
            connection: 100,
            firstSeen: 500,
            now: 500 + five + 1,
            idleness: .idle(since: 500)
        ),
        Row(
            name: "a connection older than the first sighting, exactly five minutes after the sighting",
            covered: [.process, .connection],
            connection: 100,
            firstSeen: 500,
            now: 500 + five,
            idleness: .notIdle(quietSince: 500)
        ),
        // Odd clocks (review G2): what is dated after now is taken as at now.
        Row(
            name: "the review's case: a connection at 302 seconds, with now at 301",
            covered: [.process, .connection],
            connection: 302,
            now: 301,
            idleness: .notIdle(quietSince: 301)
        ),
        Row(
            name: "evidence later than now is not quiet yet, and is taken as at now",
            covered: [.process, .connection],
            connection: 900,
            now: 800,
            idleness: .notIdle(quietSince: 800)
        ),
        Row(
            name: "evidence exactly at now is at now",
            covered: [.process, .connection],
            connection: 800,
            now: 800,
            idleness: .notIdle(quietSince: 800)
        ),
        Row(
            name: "a gap that ends after now is taken as ending at now",
            covered: [.process, .connection],
            connection: 100,
            gapEnd: 900,
            now: 800,
            idleness: .notIdle(quietSince: 800)
        ),
        Row(
            name: "a first sighting after now is taken as at now",
            covered: [.process, .connection],
            firstSeen: 900,
            now: 800,
            idleness: .notIdle(quietSince: 800)
        ),
        Row(
            name: "evidence later than now cannot make a session idle, however old the first sighting",
            covered: [.process, .connection],
            connection: 5000,
            now: 4000,
            idleness: .notIdle(quietSince: 4000)
        ),
    ]

    @Test(arguments: rows)
    func `the rule gives each row its state`(_ row: Row) {
        let state = IdleRule.idleness(
            of: row.activity,
            firstSeen: SessionFixture.at(row.firstSeen),
            latestGapEnd: row.gapEnd.map(SessionFixture.at),
            now: SessionFixture.at(row.now)
        )

        #expect(state == row.idleness.value)
    }
}
