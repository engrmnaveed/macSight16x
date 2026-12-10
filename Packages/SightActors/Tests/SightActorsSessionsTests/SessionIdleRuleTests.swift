// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 2 (decision #60 c): a session is idle after five minutes of observed time with no activity of a kind Sight
// covers, never counted from before the end of the latest gap in observation. With processes alone as the evidence,
// idle is not claimed: the state says "not covered", never "idle".
//
// Times are seconds after `SessionFixture.start`. The session was first seen at second 0 unless a row says otherwise.

/// The answer a row expects, with its times as seconds after the start.
enum ExpectedIdleness: Sendable {
    case notCovered
    case notIdle(quietSince: Double)
    case idle(since: Double)

    var value: SessionIdleness {
        switch self {
        case .notCovered: .notCovered
        case let .notIdle(since): .notIdle(quietSince: SessionFixture.at(since))
        case let .idle(since): .idle(since: SessionFixture.at(since))
        }
    }
}

@Suite("When a session is idle")
struct SessionIdleRuleTests {
    /// What a row gives the rule: which kinds a source feeds, the latest moment of each, and the gap and the clock.
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        var covered: Set<ActivityKind>
        var process: Double?
        var connection: Double?
        var cpu: Double?
        var firstSeen: Double = 0
        var gapEnd: Double?
        let now: Double
        let idleness: ExpectedIdleness

        var testDescription: String {
            name
        }

        var activity: SessionActivity {
            var activity = SessionActivity(covering: covered)
            for (kind, moment) in [(ActivityKind.process, process), (.connection, connection), (.cpu, cpu)] {
                if let moment {
                    activity.note(ActivityEvidence(kind: kind, moment: SessionFixture.at(moment)))
                }
            }
            return activity
        }
    }

    static let five = 300.0

    static let rows: [Row] = [
        // Processes alone: never idle, however quiet.
        Row(name: "processes alone, just started", covered: [.process], process: 0, now: 1, idleness: .notCovered),
        Row(name: "processes alone, an hour quiet", covered: [.process], process: 0, now: 3600, idleness: .notCovered),
        Row(name: "processes alone, nothing seen", covered: [.process], now: 3600, idleness: .notCovered),
        Row(name: "nothing covered at all", covered: [], now: 3600, idleness: .notCovered),
        // Connections covered: five minutes of quiet from the start.
        Row(
            name: "connections covered, none yet, four minutes in",
            covered: [.process, .connection],
            process: 0,
            now: 240,
            idleness: .notIdle(quietSince: 0)
        ),
        Row(
            name: "connections covered, none yet, exactly five minutes in",
            covered: [.process, .connection],
            process: 0,
            now: five,
            idleness: .notIdle(quietSince: 0)
        ),
        Row(
            name: "connections covered, none yet, one second past five minutes",
            covered: [.process, .connection],
            process: 0,
            now: five + 1,
            idleness: .idle(since: 0)
        ),
        // The latest evidence of any covered kind starts the quiet.
        Row(
            name: "a connection at one minute, exactly five minutes later",
            covered: [.process, .connection],
            process: 0,
            connection: 60,
            now: 60 + five,
            idleness: .notIdle(quietSince: 60)
        ),
        Row(
            name: "a connection at one minute, one second past five minutes later",
            covered: [.process, .connection],
            process: 0,
            connection: 60,
            now: 60 + five + 1,
            idleness: .idle(since: 60)
        ),
        Row(
            name: "a process starting counts as activity once idle can be told",
            covered: [.process, .connection],
            process: 500,
            connection: 0,
            now: 700,
            idleness: .notIdle(quietSince: 500)
        ),
        Row(
            name: "the quiet counted from a process starting runs out five minutes after it",
            covered: [.process, .connection],
            process: 500,
            connection: 0,
            now: 500 + five + 1,
            idleness: .idle(since: 500)
        ),
        Row(
            name: "the latest of three kinds is where the quiet starts",
            covered: [.process, .connection, .cpu],
            process: 150,
            connection: 100,
            cpu: 200,
            now: 200 + five + 1,
            idleness: .idle(since: 200)
        ),
        Row(
            name: "CPU alone can tell idle",
            covered: [.process, .cpu],
            process: 0,
            cpu: 10,
            now: 10 + five + 1,
            idleness: .idle(since: 10)
        ),
        Row(
            name: "evidence from a kind whose source was not declared still counts it covered",
            covered: [.process],
            process: 0,
            connection: 50,
            now: 50 + five + 1,
            idleness: .idle(since: 50)
        ),
        // Gaps: quiet is never counted from before the end of the latest gap.
        Row(
            name: "a gap ended after the last activity, four minutes ago",
            covered: [.process, .connection],
            process: 0,
            connection: 100,
            gapEnd: 1000,
            now: 1240,
            idleness: .notIdle(quietSince: 1000)
        ),
        Row(
            name: "a gap ended after the last activity, exactly five minutes ago",
            covered: [.process, .connection],
            process: 0,
            connection: 100,
            gapEnd: 1000,
            now: 1000 + five,
            idleness: .notIdle(quietSince: 1000)
        ),
        Row(
            name: "a gap ended after the last activity, one second past five minutes ago",
            covered: [.process, .connection],
            process: 0,
            connection: 100,
            gapEnd: 1000,
            now: 1000 + five + 1,
            idleness: .idle(since: 1000)
        ),
        Row(
            name: "a gap that ended before the last activity changes nothing",
            covered: [.process, .connection],
            process: 0,
            connection: 100,
            gapEnd: 50,
            now: 100 + five + 1,
            idleness: .idle(since: 100)
        ),
        Row(
            name: "a gap that ended before the session was first seen changes nothing",
            covered: [.process, .connection],
            firstSeen: 500,
            gapEnd: 100,
            now: 500 + five + 1,
            idleness: .idle(since: 500)
        ),
        Row(
            name: "no gap: the quiet is counted from the last activity",
            covered: [.process, .connection],
            process: 0,
            connection: 100,
            now: 100 + five + 1,
            idleness: .idle(since: 100)
        ),
        // Odd clocks.
        Row(
            name: "evidence later than now is not quiet yet",
            covered: [.process, .connection],
            connection: 900,
            now: 800,
            idleness: .notIdle(quietSince: 900)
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

    @Test func `five minutes is the limit`() {
        #expect(IdleRule.quietLimit == 300)
    }

    // The evidence a session holds.

    @Test func `a kind nobody feeds is not covered, and a kind that is fed has no moment until one is noted`() {
        let activity = SessionActivity(covering: [.process])

        #expect(activity.latest(.process) == .known(nil))
        #expect(activity.latest(.connection) == .unknown(.notCovered))
        #expect(activity.latest(.cpu) == .unknown(.notCovered))
    }

    @Test func `noting evidence keeps the latest moment and never moves back`() {
        var activity = SessionActivity(covering: [.process, .connection])
        activity.note(ActivityEvidence(kind: .connection, moment: SessionFixture.at(100)))
        activity.note(ActivityEvidence(kind: .connection, moment: SessionFixture.at(40)))

        #expect(activity.latest(.connection) == .known(SessionFixture.at(100)))

        activity.note(ActivityEvidence(kind: .connection, moment: SessionFixture.at(160)))

        #expect(activity.latest(.connection) == .known(SessionFixture.at(160)))
        #expect(activity.latest(.process) == .known(nil))
    }

    @Test func `evidence of a kind makes it covered`() {
        var activity = SessionActivity(covering: [.process])
        activity.note(ActivityEvidence(kind: .connection, moment: SessionFixture.at(5)))

        #expect(activity.latest(.connection) == .known(SessionFixture.at(5)))
    }

    @Test func `covering a kind later keeps what was noted`() {
        var activity = SessionActivity(covering: [.process])
        activity.cover(.connection)

        #expect(activity.latest(.connection) == .known(nil))

        activity.note(ActivityEvidence(kind: .connection, moment: SessionFixture.at(5)))
        activity.cover(.connection)

        #expect(activity.latest(.connection) == .known(SessionFixture.at(5)))
    }

    @Test func `only a connection or CPU tells a working agent from a waiting one`() {
        #expect(!ActivityKind.process.tellsWorkingFromWaiting)
        #expect(ActivityKind.connection.tellsWorkingFromWaiting)
        #expect(ActivityKind.cpu.tellsWorkingFromWaiting)
        #expect(Set(ActivityKind.allCases) == [.process, .connection, .cpu])
    }

    @Test func `evidence is a plain value that survives coding`() throws {
        let evidence = ActivityEvidence(kind: .connection, moment: SessionFixture.at(12))

        let decoded = try JSONDecoder().decode(ActivityEvidence.self, from: JSONEncoder().encode(evidence))

        #expect(decoded == evidence)
    }
}
