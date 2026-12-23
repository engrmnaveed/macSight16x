// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A session going on, once its connections are counted: "Working" and "Idle" are said only on evidence that was
/// watched for, and quiet is never counted from what was not seen.
struct OngoingSessionTests {
    static let start = 0.0

    /// A session begun at 0, whose processes the engine watches, last active at `active`.
    static func session(
        _ subject: Subject,
        active: Double? = 10,
        latestGapEnd: Double? = nil,
        activeToday: Figure<Duration> = Figure(notKnown: .notReported)
    ) -> OngoingSession {
        var activity = SessionActivity(covering: [.process])
        if let active {
            activity.note(ActivityEvidence(kind: .process, moment: Clock.at(active)))
        }
        return OngoingSession(
            subject: subject,
            project: .named(ObservedString("acme-api"), parent: nil),
            start: .began(Clock.at(start)),
            activity: activity,
            latestGapEnd: latestGapEnd.map(Clock.at),
            activeToday: activeToday
        )
    }

    /// A connection of the subject's, from one moment to another.
    static func today(_ subject: Subject, from: Double, to: Double, _ more: [BurstGrouper.Input] = []) throws
        -> ActorsToday
    {
        try ActorsToday([Flow.ended(subject, Places.service("svc-a"), from: from, to: to)] + more)
    }

    @Test func `with its connections read, a session works while one was active in the last five minutes`() throws {
        let agent = try Subjects.registered("Claude Code")
        let today = try Self.today(agent, from: 100, to: 200)
        let run = try Self.session(agent).run(today: today, at: Marks.watermark(at: 499))
        #expect(run.activity == .working)
        #expect(run.lastActive == .known(Clock.at(200)))
        #expect(run.start == .began(Clock.at(0)))
    }

    @Test func `after more than five minutes with nothing it is idle since its last activity, of either kind`() throws {
        let agent = try Subjects.registered("Codex")
        let active = Figure(exactly: Duration.seconds(200))
        let today = try Self.today(agent, from: 100, to: 200)
        let byConnection = try Self.session(agent, activeToday: active).run(today: today, at: Marks.watermark(at: 501))
        #expect(byConnection.activity == .idle(since: Clock.at(200), activeToday: active))
        #expect(byConnection.lastActive == .known(Clock.at(200)))
        let byProcess = try Self.session(agent, active: 300).run(today: today, at: Marks.watermark(at: 700))
        #expect(byProcess.lastActive == .known(Clock.at(300)))
        #expect(byProcess.activity == .idle(since: Clock.at(300), activeToday: Figure(notKnown: .notReported)))
    }

    /// Another session's connections are no evidence of this one's.
    @Test func `only the session's own connections count`() throws {
        let agent = try Subjects.registered("Codex")
        let other = try Subject(
            id: agent.id, session: SessionID(), kind: .agent, name: agent.name, basis: agent.basis
        )
        let run = try Self.session(agent).run(
            today: Self.today(other, from: 100, to: 600),
            at: Marks.watermark(at: 601)
        )
        #expect(run.lastActive == .known(Clock.at(10)))
        #expect(run.activity == .idle(since: Clock.at(10), activeToday: Figure(notKnown: .notReported)))
    }

    /// The lead's ruling Q23 on M2-12: with processes alone the evidence cannot tell working from waiting.
    @Test func `with the connection stream not read, neither working nor idle is said`() throws {
        let agent = try Subjects.registered("Claude Code")
        let notRead = Watermark(
            connections: .unknown(.notCovered), processes: .known(Clock.at(900)), now: Clock.at(900)
        )
        let run = try Self.session(agent).run(today: Self.today(agent, from: 100, to: 890), at: notRead)
        #expect(run.activity == .notCovered)
        #expect(run.lastActive == .known(Clock.at(10)))
    }

    @Test func `quiet is not counted past what the streams were read through`() throws {
        let agent = try Subjects.registered("Codex")
        let today = try Self.today(agent, from: 100, to: 200)
        for (connections, processes) in [(400.0, 900.0), (900, 400)] {
            let behind = Watermark(
                connections: .known(Clock.at(connections)),
                processes: .known(Clock.at(processes)),
                now: Clock.at(900)
            )
            #expect(try Self.session(agent).run(today: today, at: behind).activity == .working)
        }
    }

    /// What happened inside a gap was not seen, so a session is not idle since before it.
    @Test func `quiet is not counted from before a gap in either stream`() throws {
        let agent = try Subjects.registered("Codex")
        let notKnown = Figure<Duration>(notKnown: .notReported)
        for stream in [StreamKind.connections, .processes] {
            let gap = try Marks.gap(300, 1000, stream: stream)
            let today = try Self.today(agent, from: 100, to: 200, [gap])
            let justAfter = try Self.session(agent).run(today: today, at: Marks.watermark(at: 1200))
            #expect(justAfter.activity == .working)
            let later = try Self.session(agent).run(today: today, at: Marks.watermark(at: 1400))
            #expect(later.activity == .idle(since: Clock.at(1000), activeToday: notKnown))
            #expect(later.lastActive == .known(Clock.at(200)))
        }
        let own = try Self.session(agent, latestGapEnd: 1000)
            .run(today: Self.today(agent, from: 100, to: 200), at: Marks.watermark(at: 1400))
        #expect(own.activity == .idle(since: Clock.at(1000), activeToday: notKnown))
    }

    @Test func `nothing noted of a watched session is not a time it was last active`() throws {
        let agent = try Subjects.registered("Codex")
        let run = try Self.session(agent, active: nil).run(today: ActorsToday([]), at: Marks.watermark(at: 100))
        #expect(run.lastActive == .unknown(.notReported))
        #expect(run.activity == .working)
        let blind = OngoingSession(
            subject: agent, project: .notKnown, start: .seenSince(Clock.at(0)), activity: SessionActivity(covering: [])
        )
        let notRead = Watermark(connections: .unknown(.notCovered), processes: .unknown(.notCovered), now: Clock.at(9))
        #expect(try blind.run(today: ActorsToday([]), at: notRead).lastActive == .unknown(.notCovered))
    }

    @Test func `a session of another account, or of no agent, is refused`() throws {
        let agent = try Subjects.registered("Codex")
        let another = try Subject(
            id: agent.id, session: agent.session, kind: .agent, name: agent.name, basis: agent.basis, account: .another
        )
        #expect(throws: AgentsInputRefusal.anotherAccount) {
            try Self.session(another).run(today: ActorsToday([]), at: Marks.watermark(at: 100))
        }
        #expect(throws: AgentsInputRefusal.notAnAgentOrBot) {
            try Self.session(Subjects.observed("app-a")).run(today: ActorsToday([]), at: Marks.watermark(at: 100))
        }
    }

    @Test func `nothing of a session or a reading is printed`() throws {
        let session = try Self.session(Subjects.bot("do-not-print"))
        let reading = AgentsReading(inputs: [], sessions: [session], recognizesBots: true)
        var dumped = ""
        dump(session, to: &dumped)
        dump(reading, to: &dumped)
        #expect(!dumped.contains("do-not-print") && !"\(session) \(reading)".contains("do-not-print"))
    }
}
