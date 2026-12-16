// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// A row of the Agents list: its state line, when it was last active, its project and its reach. "Working" and "Idle"
/// only when idleness is covered (the lead's ruling Q23), "at least" where Sight saw only part of a length, and never a
/// length of "0 seconds".
struct AgentRowSentenceTests {
    static let now = SampleTime.now

    static func state(_ run: AgentRun, now: Date = now) -> String {
        Sentence.agentState(run, now: now, context: AgentsWords.context).text
    }

    static func agent(
        start: AgentRun.Start = .began(SampleTime.at(9, 12)),
        activity: AgentRun.Activity = .working,
        lastActive: Observed<Date> = .unknown(.notCovered)
    ) throws -> AgentRun {
        try Agents.run(Subjects.registered("Claude Code"), start: start, activity: activity, lastActive: lastActive)
    }

    static func bot(start: AgentRun.Start, activity: AgentRun.Activity = .notCovered) throws -> AgentRun {
        try Agents.run(Agents.observed("OpenClaw", kind: .bot), project: .none, start: start, activity: activity)
    }

    // MARK: Working and running

    @Test func `an agent that is working, for as long as it has run, or at least as long as Sight saw it`() throws {
        #expect(try Self.state(Self.agent()) == "Working for 50 min")
        #expect(try Self.state(Self.agent(start: .seenSince(SampleTime.at(9, 12)))) == "Working for at least 50 min")
        #expect(try Self.state(Self.agent(start: .began(Self.now.addingTimeInterval(-12)))) == "Working for 12 seconds")
        #expect(try Self.state(Self.agent(start: .began(Self.now.addingTimeInterval(-1)))) == "Working for 1 second")
        #expect(try Self.state(Self.agent(start: .began(SampleTime.at(8, 2)))) == "Working for 2 h")
        #expect(try Self.state(Self.agent(start: .began(Self.now.addingTimeInterval(-3 * 86400)))) ==
            "Working for 3 days")
    }

    @Test func `with idleness not covered an agent is running, never working or idle (ruling Q23)`() throws {
        #expect(try Self.state(Self.agent(activity: .notCovered)) == "Running for 50 min")
        #expect(try Self.state(Self.agent(start: .seenSince(SampleTime.at(9, 12)), activity: .notCovered))
            == "Running for at least 50 min")
        #expect(try Self.state(Self.agent(start: .began(Self.now), activity: .notCovered)) == "Running")
    }

    @Test func `with no length to say the state stands alone, never "0 seconds"`() throws {
        let starts: [AgentRun.Start] = [
            .began(Self.now), .began(Self.now.addingTimeInterval(-0.5)), .began(Self.now.addingTimeInterval(60)),
            .began(.distantPast), .began(Date(timeIntervalSinceReferenceDate: .nan)),
            .seenSince(Self.now.addingTimeInterval(0.9)),
        ]
        for start in starts {
            #expect(try Self.state(Self.agent(start: start)) == "Working")
            #expect(try Self.state(Self.agent(start: start, activity: .notCovered)) == "Running")
            #expect(try Self.state(Self.bot(start: start)) == "Always on")
        }
    }

    // MARK: Idle

    static let since = SampleTime.at(9, 40)
    static let began = AgentRun.Start.began(SampleTime.at(8, 5))

    static func active(_ minutes: Int, _ coverage: Coverage = .exact) throws -> Figure<Duration> {
        try Figure(.known(.seconds(minutes * 60)), coverage: coverage)
    }

    static func notKnown() throws -> Figure<Duration> {
        try Figure(.unknown(.notReported), coverage: .exact)
    }

    /// An idle agent begun at 08:05, quiet since 09:40.
    static func idle(
        _ active: Figure<Duration>,
        start: AgentRun.Start = began,
        lastActive: Observed<Date> = .known(since)
    ) throws -> AgentRun {
        try agent(start: start, activity: .idle(since: since, activeToday: active), lastActive: lastActive)
    }

    @Test func `an idle agent, with how long it was active today when that is known exactly`() throws {
        #expect(try Self.state(Self.idle(Self.active(95))) == "Idle 22 min · active 1 h 35 min today")
        #expect(try Self.state(Self.idle(Self.notKnown())) == "Idle 22 min")
        let inferred = try Self.active(95, .inferred)
        #expect(try Self.state(Self.idle(inferred)) == "Idle 22 min")
        for nothing in [Duration.zero, .milliseconds(500)] {
            let none = try Figure<Duration>(.known(nothing), coverage: .exact)
            #expect(try Self.state(Self.idle(none)) == "Idle 22 min")
        }
    }

    /// The lead's ruling F6 on the review: a time active today that Sight saw only part of reads "at least", from a
    /// lower bound or from a run Sight saw only after it began.
    @Test func `a time active today Sight saw only part of reads at least`() throws {
        let sampled = try Self.active(95, .sampled)
        #expect(try Self.state(Self.idle(sampled)) == "Idle 22 min · active at least 1 h 35 min today")
        let seen = try Self.idle(Self.active(95), start: .seenSince(SampleTime.at(8, 5)))
        #expect(Self.state(seen) == "Idle 22 min · active at least 1 h 35 min today")
        let seenSince = AgentRun.Start.seenSince(SampleTime.at(8, 5))
        let both = try Self.idle(Self.active(95), start: seenSince, lastActive: .unknown(.notCovered))
        #expect(Self.state(both) == "Idle at least 22 min · active at least 1 h 35 min today")
    }

    /// A time active today longer than the day had gone on when the quiet began is never said.
    @Test func `a time active today longer than the day so far is not said`() throws {
        let early = try Agents.run(
            Subjects.registered("Claude Code"),
            start: .seenSince(SampleTime.at(-5, 0)),
            activity: .idle(since: SampleTime.at(0, 30), activeToday: Self.active(95)),
            lastActive: .known(SampleTime.at(0, 30))
        )
        #expect(Self.state(early) == "Idle 9 h 32 min")
    }

    /// The lead's ruling K1 on the check: a run quiet since before today began was not active today, so the time
    /// active is said only when the quiet began on the same day as now, in the formatter's calendar.
    @Test func `a run quiet since before today has no time active today`() throws {
        let yesterday = try Agents.run(
            Subjects.registered("Codex"),
            start: .began(SampleTime.at(-4, 0)),
            activity: .idle(since: SampleTime.at(-1, 0), activeToday: Self.active(95)),
            lastActive: .known(SampleTime.at(-1, 0))
        )
        #expect(Self.state(yesterday) == "Idle 11 h 2 min")
        #expect(Self.state(yesterday, now: SampleTime.at(0, 30)) == "Idle 1 h 30 min")
        // A quiet that began today, just after midnight, still says what it was active today.
        let justAfterMidnight = try Agents.run(
            Subjects.registered("Codex"),
            start: .began(SampleTime.at(0, 0)),
            activity: .idle(since: SampleTime.at(0, 3), activeToday: Self.active(3)),
            lastActive: .known(SampleTime.at(0, 3))
        )
        #expect(Self.state(justAfterMidnight, now: SampleTime.at(0, 30)) == "Idle 27 min · active 3 min today")
    }

    /// The quiet is counted from the latest of the last activity, a gap's end and the first sighting (`IdleRule`): only
    /// from the last activity is it how long the agent has been idle; otherwise it is at least that.
    @Test func `a quiet not counted from the last activity is at least that long`() throws {
        for lastActive in [Observed<Date>.unknown(.notCovered), .known(SampleTime.at(9, 30))] {
            let gap = try Self.idle(Self.active(95), lastActive: lastActive)
            #expect(Self.state(gap) == "Idle at least 22 min · active 1 h 35 min today")
            let alone = try Self.idle(Self.notKnown(), lastActive: lastActive)
            #expect(Self.state(alone) == "Idle at least 22 min")
        }
    }

    @Test func `an idle agent whose quiet is ahead of now is idle, with no length`() throws {
        let ahead = Self.now.addingTimeInterval(30)
        let run = try Self.agent(
            start: Self.began,
            activity: .idle(since: ahead, activeToday: Self.active(95)),
            lastActive: .known(ahead)
        )
        #expect(Self.state(run) == "Idle")
    }

    // MARK: Bots

    @Test func `a bot is always on, whatever is known of its idleness`() throws {
        let start = Self.now.addingTimeInterval(-(19 * 86400 + 3600))
        let activities: [AgentRun.Activity] = try [
            .working, .notCovered, .idle(since: Self.since, activeToday: Self.active(95)),
        ]
        for activity in activities {
            #expect(try Self.state(Self.bot(start: .began(start), activity: activity)) == "Always on · 19 days")
        }
        #expect(try Self.state(Self.bot(start: .seenSince(start))) == "Always on · at least 19 days")
        #expect(try Self.state(Self.bot(start: .began(Self.now.addingTimeInterval(-86400)))) == "Always on · 1 day")
        #expect(try Self.state(Self.bot(start: .began(SampleTime.at(9, 12)))) == "Always on · 50 min")
    }

    @Test func `a state line has no names, and reads the same in both readings`() throws {
        let sentence = try Sentence.agentState(Self.agent(), now: Self.now, context: AgentsWords.context)
        #expect(sentence.reading(.plain).text == sentence.reading(.styled).text)
        #expect(sentence.reading(.plain).names.isEmpty && sentence.reading(.styled).names.isEmpty)
    }

    // MARK: Last active

    static func lastActive(
        _ moment: Observed<Date>,
        _ context: SentenceContext = Formats24.context,
        activity: AgentRun.Activity = .working
    ) throws -> String? {
        let run = try Self.agent(activity: activity, lastActive: moment)
        return Sentence.lastActive(run, now: Self.now, context: context)?.text
    }

    @Test func `when a run was last active, in the system's format`() throws {
        #expect(try Self.lastActive(.known(SampleTime.at(3, 10))) == "Last active 03:10")
        #expect(try Self.lastActive(.known(Self.now.addingTimeInterval(-180))) == "Last active 3 min ago")
        #expect(try Self.lastActive(.known(Self.now)) == "Last active just now")
        #expect(try Self.lastActive(.known(SampleTime.at(-1, 58))) == "Last active yesterday at 23:58")
        #expect(try Self.lastActive(.known(SampleTime.at(-48, 0))) == "Last active on 7 Dec at 00:00")
        #expect(try Self.lastActive(.unknown(.notCovered)) == nil)
        #expect(try Self.lastActive(.known(Date(timeIntervalSinceReferenceDate: .nan))) == nil)
        let english = try #require(try Self.lastActive(.known(SampleTime.at(-1, 58)), AgentsWords.context))
        #expect(english.hasPrefix("Last active yesterday at 11:58") && english.hasSuffix("PM"))
    }

    /// The lead's ruling F1 on the review: with processes alone the last activity is only the last process start or
    /// exit, so "Last active" beside "Running" would say how long the agent has been idle, which Sight cannot tell.
    @Test func `no last active is said while idleness is not covered`() throws {
        #expect(try Self.lastActive(.known(SampleTime.at(9, 13)), activity: .notCovered) == nil)
        let bot = try Agents.run(
            Agents.observed("OpenClaw", kind: .bot),
            activity: .notCovered,
            lastActive: .known(SampleTime.at(3, 10))
        )
        #expect(Sentence.lastActive(bot, now: Self.now, context: Formats24.context) == nil)
        let idle = try AgentRun.Activity.idle(since: SampleTime.at(3, 10), activeToday: Self.notKnown())
        #expect(try Self.lastActive(.known(SampleTime.at(3, 10)), activity: idle) == "Last active 03:10")
    }

    /// The lead's ruling F7 on the review: a moment ahead of now is read as now, as the status sentences and the idle
    /// rule read one, so no time to come is ever said.
    @Test func `a last activity ahead of now reads as just now`() throws {
        for ahead: TimeInterval in [30, 28 * 60, 86400] {
            #expect(try Self.lastActive(.known(Self.now.addingTimeInterval(ahead))) == "Last active just now")
        }
    }

    // MARK: Project

    static func project(_ project: AgentRun.Project, _ kind: SentenceReading.Kind = .plain) throws -> SentenceReading {
        let run = try Agents.run(Subjects.registered("Claude Code"), project: project)
        return Sentence.agentProject(run, context: AgentsWords.context).reading(kind)
    }

    @Test func `a project by its folder's name, with its span, always quoted in the plain reading`() throws {
        let styled = try Self.project(.named(ObservedString("acme-api"), parent: nil), .styled)
        #expect(styled.text == "acme-api")
        #expect(styled.names.map(\.slot) == [.project])
        #expect(styled.names.map(\.origin) == [.observed])
        #expect(styled.names.map { String(styled.text[$0.range]) } == ["acme-api"])
        let plain = try Self.project(.named(ObservedString("acme-api"), parent: nil))
        #expect(plain.text == "\u{201C}acme-api\u{201D}")
        #expect(plain.names.map { String(plain.text[$0.range]) } == ["acme-api"])
    }

    /// The lead's ruling F5 on the review: a project of one word named like one of Sight's words stands alone in its
    /// cell, so the plain reading, which VoiceOver hears, always quotes it ("Claude Code, “Held”").
    @Test(arguments: ["Idle", "Held", "Stopped", "New", "Paused", "You", "Working"])
    func `a project of one word named like Sight's words is quoted in the plain reading`(_ name: String) throws {
        #expect(try Self.project(.named(ObservedString(name), parent: nil)).text == "\u{201C}\(name)\u{201D}")
        #expect(try Self.project(.named(ObservedString(name), parent: nil), .styled).text == name)
    }

    @Test func `a project whose name collides with another's names its parent folder`() throws {
        let work = try Self.project(.named(ObservedString("acme-api"), parent: .named(ObservedString("work"))))
        #expect(work.text == "\u{201C}acme-api\u{201D} in \u{201C}work\u{201D}")
        #expect(work.names.map(\.slot) == [.project, .project])
        #expect(work.names.map { String(work.text[$0.range]) } == ["acme-api", "work"])
        let inWork = AgentRun.Project.named(ObservedString("acme-api"), parent: .named(ObservedString("work")))
        let styled = try Self.project(inWork, .styled)
        #expect(styled.text == "acme-api in work")
        let home = try Self.project(.named(ObservedString("acme-api"), parent: .homeFolder), .styled)
        #expect(home.text == "acme-api in your home folder")
        #expect(home.names.map { String(home.text[$0.range]) } == ["acme-api"])
        // A parent with nothing readable left tells nothing apart, and is left out, as `ProjectLabel` leaves it.
        let blank = ObservedString("\u{200B}")
        #expect(try Self.project(.named(ObservedString("acme-api"), parent: .named(blank)), .styled).text == "acme-api")
    }

    @Test func `no project, a project not known, and a name with nothing readable left`() throws {
        #expect(try Self.project(.none).text == "No project")
        #expect(try Self.project(.notKnown).text == "Project not known")
        let unreadable = ObservedString("\u{200B} \u{2066}")
        let blank = try Self.project(.named(unreadable, parent: .named(ObservedString("work"))))
        #expect(blank.text == "No readable name")
        #expect(blank.names.isEmpty)
    }

    // MARK: Reach

    @Test func `a run's reach is said where it is worth a look, and only from what is known`() throws {
        func reach(_ exposure: Observed<AgentRun.Reach>) throws -> String? {
            try Sentence.agentReach(Agents.run(Agents.observed("OpenClaw", kind: .bot), exposure: exposure))?.text
        }
        #expect(try reach(.known(.anyDeviceOnYourNetwork)) == "Reachable from your network")
        #expect(try reach(.known(.notKnown)) == "May be reachable from your network")
        #expect(try reach(.known(.thisMacOnly)) == nil)
        #expect(try reach(.known(.none)) == nil)
        #expect(try reach(.unknown(.notCovered)) == nil)
    }
}
