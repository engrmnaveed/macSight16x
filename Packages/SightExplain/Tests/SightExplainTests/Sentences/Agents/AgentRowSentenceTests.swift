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
    static let active = Observed<Duration>.known(.seconds(95 * 60))

    @Test func `an idle agent, with how long it was active today when that is known`() throws {
        let idle = AgentRun.Activity.idle(since: Self.since, activeToday: Self.active)
        let exact = try Self.agent(activity: idle, lastActive: .known(Self.since))
        #expect(Self.state(exact) == "Idle 22 min · active 1 h 35 min today")
        let notKnown = try Self.agent(
            activity: .idle(since: Self.since, activeToday: .unknown(.notReported)),
            lastActive: .known(Self.since)
        )
        #expect(Self.state(notKnown) == "Idle 22 min")
        for nothing in [Duration.zero, .milliseconds(500)] {
            let none = try Self.agent(
                activity: .idle(since: Self.since, activeToday: .known(nothing)),
                lastActive: .known(Self.since)
            )
            #expect(Self.state(none) == "Idle 22 min")
        }
    }

    /// The quiet is counted from the latest of the last activity, a gap's end and the first sighting (`IdleRule`): only
    /// from the last activity is it how long the agent has been idle; otherwise it is at least that.
    @Test func `a quiet not counted from the last activity is at least that long`() throws {
        for lastActive in [Observed<Date>.unknown(.notCovered), .known(SampleTime.at(9, 30))] {
            let idle = AgentRun.Activity.idle(since: Self.since, activeToday: Self.active)
            let gap = try Self.agent(activity: idle, lastActive: lastActive)
            #expect(Self.state(gap) == "Idle at least 22 min · active 1 h 35 min today")
            let alone = try Self.agent(
                activity: .idle(since: Self.since, activeToday: .unknown(.notReported)),
                lastActive: lastActive
            )
            #expect(Self.state(alone) == "Idle at least 22 min")
        }
    }

    @Test func `an idle agent whose quiet is ahead of now is idle, with no length`() throws {
        let ahead = Self.now.addingTimeInterval(30)
        let run = try Self.agent(activity: .idle(since: ahead, activeToday: Self.active), lastActive: .known(ahead))
        #expect(Self.state(run) == "Idle")
    }

    // MARK: Bots

    @Test func `a bot is always on, whatever is known of its idleness`() throws {
        let start = Self.now.addingTimeInterval(-(19 * 86400 + 3600))
        let activities: [AgentRun.Activity] = [
            .working, .notCovered, .idle(since: Self.since, activeToday: Self.active),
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

    @Test func `when a run was last active, in the system's format`() throws {
        func text(_ moment: Observed<Date>, _ context: SentenceContext = Formats24.context) throws -> String? {
            try Sentence.lastActive(Self.agent(lastActive: moment), now: Self.now, context: context)?.text
        }
        #expect(try text(.known(SampleTime.at(3, 10))) == "Last active 03:10")
        #expect(try text(.known(Self.now.addingTimeInterval(-180))) == "Last active 3 min ago")
        #expect(try text(.known(Self.now)) == "Last active just now")
        #expect(try text(.known(SampleTime.at(-1, 58))) == "Last active yesterday at 23:58")
        #expect(try text(.known(SampleTime.at(-48, 0))) == "Last active on 7 Dec at 00:00")
        #expect(try text(.unknown(.notCovered)) == nil)
        #expect(try text(.known(Date(timeIntervalSinceReferenceDate: .nan))) == nil)
        let english = try #require(try text(.known(SampleTime.at(-1, 58)), AgentsWords.context))
        #expect(english.hasPrefix("Last active yesterday at 11:58") && english.hasSuffix("PM"))
    }

    // MARK: Project

    static func project(_ project: AgentRun.Project, _ kind: SentenceReading.Kind = .plain) throws -> SentenceReading {
        let run = try Agents.run(Subjects.registered("Claude Code"), project: project)
        return Sentence.agentProject(run, context: AgentsWords.context).reading(kind)
    }

    @Test func `a project by its folder's name, with its span`() throws {
        let reading = try Self.project(.named(ObservedString("acme-api"), parent: nil), .styled)
        #expect(reading.text == "acme-api")
        #expect(reading.names.map(\.slot) == [.project])
        #expect(reading.names.map(\.origin) == [.observed])
        #expect(reading.names.map { String(reading.text[$0.range]) } == ["acme-api"])
    }

    @Test func `a project whose name collides with another's names its parent folder`() throws {
        let work = try Self.project(.named(ObservedString("acme-api"), parent: .named(ObservedString("work"))))
        #expect(work.text == "acme-api in work")
        #expect(work.names.map(\.slot) == [.project, .project])
        #expect(work.names.map { String(work.text[$0.range]) } == ["acme-api", "work"])
        let home = try Self.project(.named(ObservedString("acme-api"), parent: .homeFolder))
        #expect(home.text == "acme-api in your home folder")
        #expect(home.names.map { String(home.text[$0.range]) } == ["acme-api"])
        // A parent with nothing readable left tells nothing apart, and is left out, as `ProjectLabel` leaves it.
        let blank = try Self.project(.named(ObservedString("acme-api"), parent: .named(ObservedString("\u{200B}"))))
        #expect(blank.text == "acme-api")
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
