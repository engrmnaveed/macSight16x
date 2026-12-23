// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The sample day after a person said what aider is (C5): its place in the Agents list, and Activity's word for it.
struct DemoAnswersTests {
    /// The sample day with what a person said of one of its actors.
    struct AnsweredDay {
        let activity: DemoActivity
        let reading: AgentsReading
        let today: ActorsToday
        let rows: [ListedRun]
        /// aider's row, if it has one.
        let aider: ListedRun?

        init(_ answers: [ActorID: PersonsAnswer]) throws {
            activity = try Activity.make(answers: answers)
            reading = try DemoAgents(scenario: Day.scenario, activity: activity).reading(at: Day.now)
            today = ActorsToday(reading.inputs, dayStart: reading.dayStart, at: Day.now)
            let listed = ListedRun.listed(
                reading.sessions,
                today: today,
                at: DemoActivity.watermark(at: Day.now),
                countedSince: reading.connectionsCountedSince
            )
            #expect(listed.refused == 0)
            rows = listed.rows
            let id = try SampleDayPossibleAgentTests.aider().id
            aider = rows.first { $0.run.subject.id == id }
        }

        /// What a person said of aider, by the choice they made in the sheet.
        init(_ choice: PossibleAgentAnswer) throws {
            let aider = try SampleDayPossibleAgentTests.aider().id
            try self.init(choice.kept.map { [aider: $0] } ?? [:])
        }

        var names: [String] {
            rows.map { Sentence.agentName($0.run, context: Activity.context).text }
        }
    }

    // MARK: - Its place in the list

    /// Its last connection and the last program it ran were before nine, and it was started the day before, so how
    /// long it was active today is not known and not said.
    @Test func `after Agent, aider is a row among the agents, and asks nothing more`() throws {
        let day = try AnsweredDay(.agent)
        #expect(day.reading.possibleAgents.isEmpty)
        #expect(day.names.sorted() == ["Claude Code", "Codex", "Cursor", "OpenClaw", "aider"])
        let row = try #require(day.aider)
        #expect(row.run.subject.kind == .agent)
        #expect(row.run.project == .none)
        #expect(row.run.exposure == .known(.none))
        #expect(row.run.unattended == nil)
        let state = Sentence.agentState(row.run, now: Day.now, context: Activity.context).text
        #expect(state.hasPrefix("Idle 1 h") && !state.contains("active"))
        #expect(row.totals?.services.value == .known(1))
        #expect(Sentence.agentsStatus(day.rows.map(\.run), context: Activity.context)?.text
            == "2 agents are working. 2 are idle, and 1 bot is always on.")
    }

    @Test func `after Bot, aider is a row among the bots`() throws {
        let day = try AnsweredDay(.bot)
        #expect(day.reading.possibleAgents.isEmpty)
        let row = try #require(day.aider)
        #expect(row.run.subject.kind == .bot)
        #expect(day.rows.filter { $0.run.subject.kind == .bot }.count == 2)
        #expect(Sentence.agentState(row.run, now: Day.now, context: Activity.context).text.hasPrefix("Always on"))
    }

    @Test func `after Just an app, aider is one of the apps, and has no row of its own`() throws {
        let day = try AnsweredDay(.justAnApp)
        #expect(day.reading.possibleAgents.isEmpty)
        #expect(day.aider == nil)
        #expect(day.names == ["Claude Code", "Cursor", "Codex", "OpenClaw"])
        #expect(day.today.apps.contains { Sentence.appName($0, context: Activity.context).text == "aider" })
    }

    @Test func `after Ask me later nothing changes`() throws {
        let day = try AnsweredDay(.askMeLater)
        let before = try DemoAgentsTests.reading()
        #expect(day.reading.possibleAgents == before.possibleAgents && day.reading.possibleAgents.count == 1)
        #expect(day.reading.sessions == before.sessions)
        #expect(Activity.everyRecord(day.reading.inputs) == Activity.everyRecord(before.inputs))
    }

    // MARK: - One day

    @Test(arguments: PersonsAnswer.allCases)
    func `an answer changes who aider is in Activity too, and nothing else of the day`(answer: PersonsAnswer) throws {
        let aider = try SampleDayPossibleAgentTests.aider().id
        let before = try Activity.everyRecord(Activity.make().inputs(through: Day.now))
        let day = try AnsweredDay([aider: answer])
        let after = Activity.everyRecord(day.activity.inputs(through: Day.now))
        #expect(after == Activity.everyRecord(day.reading.inputs))
        try #require(after.count == before.count)
        for (old, new) in zip(before, after) {
            guard old.subject.id == aider else {
                #expect(new == old)
                continue
            }
            #expect(new.id == old.id && new.destination == old.destination && new.bytes == old.bytes)
            #expect(new.subject.id == aider && new.subject.name == old.subject.name)
            #expect(new.verdict == .pass && new.reason == .noScope)
            #expect((new.subject.session != nil) == (answer != .app))
            #expect(new.subject.session == day.aider?.run.subject.session)
        }
        #expect(try day.activity.sessionStarts(through: Day.now)
            == Activity.make().sessionStarts(through: Day.now))
    }

    @Test func `its session is no other's`() throws {
        let sessions = try AnsweredDay(.agent).reading.sessions.compactMap(\.subject.session)
        #expect(sessions.count == 5 && Set(sessions).count == 5)
    }

    /// The tables say who the others are, and the sheet asks of none of them.
    @Test(arguments: PersonsAnswer.allCases)
    func `an answer about any other actor changes nothing`(answer: PersonsAnswer) throws {
        let aider = try SampleDayPossibleAgentTests.aider().id
        let others = Day.scenario.actors.map(\.id).filter { $0 != aider }
        #expect(others.count > 5)
        let day = try AnsweredDay(Dictionary(uniqueKeysWithValues: others.map { ($0, answer) }))
        let before = try DemoAgentsTests.reading()
        #expect(day.reading.sessions == before.sessions && day.reading.possibleAgents == before.possibleAgents)
        #expect(Activity.everyRecord(day.reading.inputs) == Activity.everyRecord(before.inputs))
    }

    /// Nothing of the demo keeps an answer: it is in the day it was given to, and in no other.
    @Test func `a new sample day asks again`() throws {
        _ = try AnsweredDay(.agent)
        #expect(try DemoAgentsTests.reading().possibleAgents.count == 1)
        #expect(try !DemoAgentsTests.names(at: Day.now).contains("aider"))
    }
}
