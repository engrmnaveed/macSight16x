// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// "Working" is said only when something of a session was seen in the last five minutes (the lead's ruling on the
/// check of the Agents list's feed): what was seen to happen, and what was only found.
struct OngoingSessionSeenTests {
    static let notKnown = Figure<Duration>(notKnown: .notReported)

    /// A session's one connection, which nothing counts, opened at 200 and still open.
    static func uncounted(_ agent: Subject) throws -> BurstGrouper.Input {
        try SampleDay.record(
            agent, Places.service("svc-a"), bytes: .unknown(.notCovered), from: Clock.at(200), seen: Clock.at(5000),
            sampled: true
        )
    }

    /// The sampling source counts no byte (the lead's rulings N1 and N2 on M2-14). A look sees that a program runs and
    /// that a connection is open, and no work and no quiet, so no session is ever called working or idle, whatever was
    /// just seen of it, one with no connection included.
    @Test func `with a source that counts nothing no session is working and none is idle`() throws {
        let agent = try Subjects.registered("Codex")
        for (today, seen) in try [(ActorsToday([]), 10.0), (ActorsToday([Self.uncounted(agent)]), 200)] {
            for moment in [seen + 1, seen + 300, seen + 301, 5000] {
                let run = try OngoingSessionTests.session(agent).run(
                    today: today, at: Marks.watermark(at: moment), countedSince: .unknown(.notCovered)
                )
                #expect(run.activity == .notCovered && run.lastActive == .unknown(.notCovered), "at \(moment)")
            }
        }
    }

    /// Where the source counts, one sighting is enough, whatever else went unseen.
    @Test func `one seen active lately is working, though nothing counts what its connection carries`() throws {
        let agent = try Subjects.registered("Codex")
        let today = try ActorsToday([Self.uncounted(agent)])
        for (moment, activity) in [
            (201.0, AgentRun.Activity.working), (500, .working), (501, .notCovered), (5000, .notCovered),
        ] {
            let run = try OngoingSessionTests.session(agent).run(today: today, at: Marks.watermark(at: moment))
            #expect(run.activity == activity, "at \(moment)")
        }
    }

    /// The first look after a gap finds what is open then. That it opened was not seen, nor when.
    @Test func `what the first look after a gap finds is not something seen to happen`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let gap = try Marks.gap(300, 1000)
        for (opened, activity) in [(1000.0, AgentRun.Activity.notCovered), (1001, .working)] {
            let record = try SampleDay.record(
                agent, place, bytes: .unknown(.notCovered), from: Clock.at(opened), sampled: true
            )
            let run = try OngoingSessionTests.session(agent).run(
                today: ActorsToday([gap, record]), at: Marks.watermark(at: 1100)
            )
            #expect(run.activity == activity, "opened at \(opened)")
        }
    }

    /// A gap hides what happened inside it, and nothing of what was seen before it or after it.
    @Test func `what was seen on either side of a gap still counts`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let gap = try Marks.gap(300, 400)
        let id = ConnectionID()
        func record(_ sent: UInt64, seen: Double, end: Double? = nil) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id, subject: agent, destination: place, bytes: .known(ByteCounts(sent: sent, received: 0)),
                firstSeen: 290, lastSeen: seen, end: end
            ))
        }
        func activity(_ inputs: [BurstGrouper.Input], at moment: Double) throws -> AgentRun.Activity {
            try OngoingSessionTests.session(agent)
                .run(today: ActorsToday(inputs), at: Marks.watermark(at: moment)).activity
        }
        let before = try [record(100, seen: 290), gap]
        #expect(try activity(before, at: 590) == .working)
        #expect(try activity(before, at: 600) == .notCovered, "nothing seen since the gap")
        #expect(try activity(before, at: 701) == .idle(since: Clock.at(400), activeToday: Self.notKnown))
        // It carried more, or ended, somewhere in the gap: the look that ends the gap says so, and not when.
        for inside in try [record(200, seen: 400), record(200, seen: 400, end: 400)] {
            #expect(try activity(before + [inside], at: 600) == .notCovered)
        }
        #expect(try activity(before + [record(200, seen: 500)], at: 600) == .working)
    }

    /// A source told of every start finds some connections already open when it begins. What such a one had carried by
    /// then says nothing of when; what it carries more from then on is seen.
    @Test func `a connection found already open is not one seen to open`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let id = ConnectionID()
        func record(_ sent: UInt64, seen: Double) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id, subject: agent, destination: place, bytes: .known(ByteCounts(sent: sent, received: 0)),
                firstSeen: 1000, firstSeenIsStart: false, lastSeen: seen
            ))
        }
        func activity(_ inputs: [BurstGrouper.Input]) throws -> AgentRun.Activity {
            try OngoingSessionTests.session(agent).run(
                today: ActorsToday(inputs), at: Marks.watermark(at: 1100), countedSince: .known(Clock.at(1000))
            ).activity
        }
        let found = try record(700, seen: 1000)
        #expect(try activity([found]) == .notCovered)
        #expect(try activity([found, record(700, seen: 1050)]) == .notCovered)
        #expect(try activity([found, record(800, seen: 1050)]) == .working)
    }

    /// The session engine notes a process, an exit or a whole session that the look ending a gap finds as activity at
    /// the gap's end (the lead's ruling N1 on the wiring's review). When it happened is not known. The two moments may
    /// come by two clocks, and then differ by a little.
    @Test func `a process found by the look that ends a gap was not seen to start or exit`() throws {
        let agent = try Subjects.registered("Codex")
        let gap = try Marks.gap(300, 1000, stream: .processes)
        let later = try Marks.gap(1010, 1020, stream: .processes)
        // The gap is the session's own, the day's, the day's before a later one, or in the connection stream too.
        let cases: [(own: Double?, inputs: [BurstGrouper.Input])] = try [
            (1000, []), (nil, [gap]), (nil, [gap, later]), (1000, [gap, Marks.gap(300, 1000)]),
        ]
        for start in [AgentRun.Start.began(Clock.at(0)), .seenSince(Clock.at(1000))] {
            for (own, inputs) in cases {
                for (noted, activity) in [
                    (1000.0, AgentRun.Activity.notCovered), (1000.000_004, .notCovered), (999.7, .notCovered),
                    (1000.3, .notCovered), (1001, .working),
                ] {
                    var processes = SessionActivity(covering: [.process])
                    processes.note(ActivityEvidence(kind: .process, moment: Clock.at(noted)))
                    let session = OngoingSession(
                        subject: agent, project: .none, start: start, activity: processes,
                        latestGapEnd: own.map(Clock.at)
                    )
                    let run = try session.run(today: ActorsToday(inputs), at: Marks.watermark(at: 1060))
                    #expect(run.activity == activity, "noted at \(noted), \(inputs.count) gaps in the day")
                }
            }
        }
    }

    /// A look that could not read every connection ends a gap in the connection stream alone, at its own time. It read
    /// the processes as always, so one it saw start was seen to (the lead's ruling R1 on the close-out's review).
    @Test func `a gap in the connection stream alone hides no process`() throws {
        let agent = try Subjects.registered("Codex")
        let connections = try Marks.gap(990, 1000)
        for inputs in try [[connections], [Marks.gap(300, 900, stream: .processes), connections]] {
            let today = ActorsToday(inputs)
            let run = try OngoingSessionTests.session(agent, active: 1000).run(
                today: today, at: Marks.watermark(at: 1060), countedSince: AgentsReading.countedAllAlong
            )
            #expect(run.activity == .working, "\(inputs.count) gaps in the day")
            #expect(today.latestGapEnd == Clock.at(1000), "quiet is still counted from after a gap in either stream")
        }
    }

    // MARK: Each connection's own moment

    /// What a session of processes last active at 10 is at 1,000, with these connections.
    private static func activity(
        _ agent: Subject,
        _ connections: [ConnectionActivity],
        after inputs: [BurstGrouper.Input] = [],
        at moment: Double = 1000
    ) throws -> AgentRun.Activity {
        try OngoingSessionTests.session(agent).run(
            today: ActorsToday(inputs + connections.map(BurstGrouper.Input.connection)),
            at: Marks.watermark(at: moment)
        ).activity
    }

    /// One connection going on is enough, wherever it stands among the others. Connections stand in the order of their
    /// first records, so the one that moved last here opened before the quiet one, or after it.
    @Test func `the latest moment seen is over every connection of the session`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let quiet = try Flow.record(subject: agent, destination: place, firstSeen: 200, end: 210)
        for opened in [100.0, 300] {
            let id = ConnectionID()
            let busy = try [(UInt64(0), opened), (500, 900)].map { sent, seen in
                try Flow.record(
                    id, subject: agent, destination: place, bytes: .known(ByteCounts(sent: sent, received: 0)),
                    firstSeen: opened, lastSeen: seen
                )
            }
            let today = ActorsToday((busy + [quiet]).map(BurstGrouper.Input.connection))
            #expect(today.actor(agent)?.latestSeen == Clock.at(900), "opened at \(opened)")
            #expect(try Self.activity(agent, busy + [quiet]) == .working, "opened at \(opened)")
        }
    }

    /// A source that saw the connection start and tells of each change gives the first count as it moved.
    @Test func `a first count is seen from a source that saw the start and counts exactly`() throws {
        let agent = try Subjects.registered("Codex")
        let record = try Flow.record(
            subject: agent, destination: Places.service("svc-a"), firstSeen: 100, lastSeen: 900
        )
        #expect(ActorsToday([.connection(record)]).actor(agent)?.latestSeen == Clock.at(900))
        #expect(try Self.activity(agent, [record]) == .working)
    }

    /// One whose count is only a lower bound may give it long after it moved.
    @Test func `a first count that is not exact is not seen`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        var coverage = ConnectionActivityTests.exactCoverage
        coverage.bytes = .sampled
        let record = try ConnectionActivity(
            id: ConnectionID(), subject: agent, tool: .subjectItself, destination: place,
            remote: Flow.remote(of: place), direction: .known(.outbound),
            bytes: .known(ByteCounts(sent: 100, received: 200)),
            firstSeen: Clock.at(100), firstSeenIsStart: true, lastSeen: Clock.at(900), end: nil,
            firstContact: Flow.firstContact(with: place), verdict: nil, reason: nil, hold: nil,
            coverage: coverage, interval: nil
        )
        #expect(ActorsToday([.connection(record)]).actor(agent)?.latestSeen == Clock.at(100))
        #expect(try Self.activity(agent, [record]) == .notCovered)
    }

    /// A gap runs from the last look that was completed: what that look saw was seen.
    @Test func `the moment a gap begins was still seen`() throws {
        let agent = try Subjects.registered("Codex")
        let record = try Flow.record(subject: agent, destination: Places.service("svc-a"), firstSeen: 300)
        let gap = try Marks.gap(300, 400)
        #expect(try Self.activity(agent, [record], after: [gap], at: 600) == .working)
    }

    /// A session seen to begin was seen to do that. One that Sight found running was not.
    @Test func `beginning is something seen, and being found is not`() throws {
        let agent = try Subjects.registered("Codex")
        for (start, activity) in [
            (AgentRun.Start.began(Clock.at(0)), AgentRun.Activity.working), (.seenSince(Clock.at(0)), .notCovered),
        ] {
            let session = OngoingSession(
                subject: agent, project: .none, start: start, activity: SessionActivity(covering: [.process])
            )
            #expect(try session.run(today: ActorsToday([]), at: Marks.watermark(at: 100)).activity == activity)
            let idle = try session.run(today: ActorsToday([]), at: Marks.watermark(at: 301)).activity
            #expect(idle == .idle(since: Clock.at(0), activeToday: Self.notKnown))
        }
    }
}
