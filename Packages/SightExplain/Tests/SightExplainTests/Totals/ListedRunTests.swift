// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The order of the Agents list (the lead's ruling Q17 on M2-12) and what is left out of it.
struct ListedRunTests {
    /// One session to list: what it is called here, and what decides its place.
    struct Row {
        let name: String
        var kind = Subject.Kind.agent
        /// When it began, and when it was last active, in seconds.
        var start = 0.0
        var active = 990.0
        /// What it sent, `nil` for a session with no connection.
        var sent: Observed<UInt64>? = .known(100)
        /// The process its session's root is, or `nil` for one with nothing to tell it apart by.
        var root: Int32?
    }

    static let now = 1000.0

    static func session(_ row: Row) throws -> (OngoingSession, [BurstGrouper.Input]) {
        let subject = try Agents.observed(row.name, kind: row.kind)
        var activity = SessionActivity(covering: [.process])
        activity.note(ActivityEvidence(kind: .process, moment: Clock.at(row.active)))
        let session = try OngoingSession(
            subject: subject,
            project: .none,
            start: .began(Clock.at(row.start)),
            activity: activity,
            tellApart: row.root.map { pid in
                try SessionTellApart(
                    root: SessionRoot(
                        process: ProcessKey(pid: pid, startMicroseconds: 0),
                        agent: BundledRegistry.entry(named: "Codex").key,
                        rule: .codeSignature
                    ),
                    project: nil,
                    host: .launchd
                )
            }
        )
        guard let sent = row.sent else { return (session, []) }
        let connection = try Flow.record(
            subject: subject,
            destination: Places.service("svc-a"),
            bytes: sent.map { ByteCounts(sent: $0, received: 0) },
            firstSeen: row.start,
            end: row.active
        )
        return (session, [.connection(connection)])
    }

    static func names(_ rows: [Row], at watermark: Watermark = Marks.watermark(at: now)) throws -> [String] {
        let made = try rows.map(session)
        let today = ActorsToday(made.flatMap(\.1) + [.watermark(watermark)])
        return ListedRun.listed(made.map(\.0), today: today, at: watermark).rows.map { row in
            if case let .observed(name) = row.run.subject.name {
                name.untrusted
            } else {
                ""
            }
        }
    }

    static let rows = [
        Row(name: "working, most", sent: .known(900)),
        Row(name: "working, less", sent: .known(300)),
        Row(name: "working, not known, first", start: 5, sent: .unknown(.notReported)),
        Row(name: "working, no connection", start: 6, sent: nil),
        Row(name: "working, not known, last", start: 7, sent: .unknown(.notCovered)),
        Row(name: "idle, most", active: 500, sent: .known(5000)),
        Row(name: "idle, less", active: 600, sent: .known(4000)),
        Row(name: "bot, most", kind: .bot, active: 100, sent: .known(9000)),
        Row(name: "bot, less", kind: .bot, sent: .known(10)),
    ]

    @Test func `working, then idle, then the bots, and in each the one that sent the most first`() throws {
        var random = SplitMix(seed: 3)
        let expected = Self.rows.map(\.name)
        for _ in 0 ..< 10 {
            #expect(try Self.names(Self.rows.shuffled(using: &random)) == expected)
        }
    }

    /// A lower bound is what a row says of what it sent ("sent at least 900 bytes"), so the rows are in its order:
    /// after a gap in the day they do not fall back to when each began.
    @Test func `a lower bound of what a row sent has its place among the others`() throws {
        let made = try [
            Row(name: "not known", start: 1, active: 990, sent: .unknown(.notReported)),
            Row(name: "at least 300", start: 2, active: 990, sent: .known(300)),
            Row(name: "at least 900", start: 3, active: 990, sent: .known(900)),
            Row(name: "exactly 500", start: 600, active: 990, sent: .known(500)),
        ].map(Self.session)
        let today = try ActorsToday(made.flatMap(\.1) + [Marks.gap(100, 200)])
        let rows = ListedRun.listed(made.map(\.0), today: today, at: Marks.watermark(at: Self.now)).rows
        #expect(rows.map { $0.totals?.sent.exact } == [nil, 500, nil, nil])
        #expect(rows.map { $0.totals?.sent.value } == [.known(900), .known(500), .known(300), .unknown(.notReported)])
    }

    /// The reading says since when the connections were counted, and the rows ask it.
    @Test func `with connections nobody counts a quiet row is running, and none is idle`() throws {
        let made = try Self.rows.map(Self.session)
        let rows = ListedRun.listed(
            made.map(\.0),
            today: ActorsToday(made.flatMap(\.1)),
            at: Marks.watermark(at: Self.now),
            countedSince: .unknown(.notCovered)
        ).rows
        #expect(rows.map(\.group) == Array(repeating: .working, count: 5) + [.running, .running, .bots, .bots])
    }

    @Test func `with idleness not covered every agent is in one group, before the bots`() throws {
        let notRead = Watermark(
            connections: .unknown(.notCovered), processes: .known(Clock.at(Self.now)), now: Clock.at(Self.now)
        )
        let rows = [
            Row(name: "bot", kind: .bot, sent: nil),
            Row(name: "late", start: 9, active: 20, sent: nil),
            Row(name: "early", start: 2, sent: nil),
        ]
        #expect(try Self.names(rows, at: notRead) == ["early", "late", "bot"])
    }

    @Test func `where nothing else does, what tells two sessions apart orders them`() throws {
        let rows = [
            Row(name: "third"), Row(name: "second", root: 20), Row(name: "first", root: 10),
        ]
        #expect(try Self.names(rows) == ["first", "second", "third"])
        #expect(try Self.names(rows.reversed()) == ["first", "second", "third"])
    }

    @Test func `the order is total: no two sessions are in no order`() throws {
        let made = try (0 ..< 6).map { _ in try Self.session(Row(name: "same")) }
        let today = ActorsToday(made.flatMap(\.1))
        let sessions = made.map(\.0)
        let one = ListedRun.listed(sessions, today: today, at: Marks.watermark(at: Self.now)).rows
        let other = ListedRun.listed(sessions.reversed(), today: today, at: Marks.watermark(at: Self.now)).rows
        #expect(one == other)
        for (place, row) in one.enumerated() {
            #expect(!row.comesBefore(row))
            for next in one.dropFirst(place + 1) {
                #expect(row.comesBefore(next) && !next.comesBefore(row))
            }
        }
    }

    @Test func `a row has its session's totals, and none when it made no connection`() throws {
        let (busy, inputs) = try Self.session(Row(name: "busy", sent: .known(700)))
        let (quiet, _) = try Self.session(Row(name: "quiet", sent: nil))
        let rows = ListedRun.listed([quiet, busy], today: ActorsToday(inputs), at: Marks.watermark(at: Self.now)).rows
        #expect(rows.map { $0.totals?.sent.exact } == [700, nil])
        #expect(rows.last?.totals == nil)
        #expect(rows.map(\.group) == [.working, .working])
    }

    @Test func `a session that cannot be right is left out and counted, and one given twice is listed once`() throws {
        let (good, _) = try Self.session(Row(name: "good"))
        let agent = good.subject
        let refused = try OngoingSession(
            subject: Subject(
                id: ActorID(), session: SessionID(), kind: .agent, name: agent.name, basis: agent.basis,
                account: .another
            ),
            project: .none,
            start: good.start,
            activity: good.activity
        )
        let (rows, count) = ListedRun.listed(
            [good, refused, good], today: ActorsToday([]), at: Marks.watermark(at: Self.now)
        )
        #expect(rows.map(\.run.subject) == [agent])
        #expect(count == 1)
    }
}
