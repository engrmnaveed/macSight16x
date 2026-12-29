// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A copy of the sample day in which Claude Code has a second session, in a project of its own, idle since 09:45. The
/// guide's day has one session of each agent, so the tables are the guide's with the second session's rows after them.
struct TwoSessionsDay {
    /// The part the second session's first process plays: a number that no command of the day has.
    static let part = SampleProcess.command(10000)

    let scenario: DemoScenario
    let activity: DemoActivity
    let policy: DemoPolicy
    let agents: DemoAgents

    /// The agent in its session in acme-api, the guide's, and in the one in docs-site.
    let first: Subject
    let second: Subject

    init(usualUpload: UInt64? = 5000) throws {
        scenario = DemoScenario(now: Day.now, tables: Self.tables(usualUpload: usualUpload))
        activity = try Activity.make(scenario: scenario)
        policy = try SampleDayPolicy.make(activity, scenario: scenario)
        agents = try DemoAgents(scenario: scenario, activity: activity)
        let starts = activity.sessionStarts(through: Day.now)
        first = try #require(starts.first { $0.project == .known(ObservedString("acme-api")) }).subject
        second = try #require(starts.first { $0.project == .known(ObservedString("docs-site")) }).subject
    }

    private static func tables(usualUpload: UInt64?) -> SampleTables {
        var tables = SampleTables()
        tables.processes.append(ProcessRow(
            role: part, pid: 46200, start: SampleDay.at(8, 50), name: "Claude Code", parent: .cursor,
            responsible: .cursor
        ))
        tables.actors.append(ActorRow(
            name: "Claude Code", kind: .agent, project: "docs-site", activity: .idle(since: SampleDay.at(9, 45)),
            processes: [part], registryKey: "claude-code"
        ))
        tables.traffic += [
            TrafficRow(
                process: part, service: .anthropic, host: "api.anthropic.com",
                remote: Endpoint(address: .ipv4(198, 51, 100, 10), port: 443), first: SampleDay.at(8, 50, 5),
                last: SampleDay.at(9, 44, 58), count: 12, sent: 120_000, received: 900_000
            ),
            // Its tool is one the first session ran too.
            TrafficRow(
                process: part, service: .github, host: "github.com",
                remote: Endpoint(address: .ipv4(198, 51, 100, 21), port: 443), first: SampleDay.at(9, 20),
                sent: 1000, received: 9000, command: .init(tool: .git)
            ),
        ]
        tables.scopes.append(ScopeRow(
            session: part, preset: .codingAgent, onNew: .stop, learned: [.anthropic], usualUpload: usualUpload
        ))
        tables.listeners.append(SampleListener(
            name: "Claude Code", session: part, port: 4321, reach: .anyDeviceOnYourNetwork
        ))
        // Between the first session's own read and its hold.
        tables.reads.append(SampleRead(
            actor: "Claude Code", session: part, thing: .sshKey, time: SampleDay.at(9, 40)
        ))
        return tables
    }

    /// The day as the Agents list has it at 10:02.
    func listed() throws -> ListedDay {
        let day = ListedDay(agents.reading(at: Day.now), at: Day.now)
        try #require(day.refused == 0)
        return day
    }
}

/// Two sessions of one agent live side by side in the sample tables: each has its own project, scope, usual upload,
/// reads and listeners, and neither changes what the day says of the other or of anybody else.
struct DemoTwoSessionsTests {
    // MARK: - The two

    @Test func `both sessions are listed, each with its own project, state and totals`() throws {
        let context = Activity.context
        let rows = try TwoSessionsDay().listed().runs.filter { DemoAgentsTests.name($0.run.subject) == "Claude Code" }
        #expect(rows.map { Sentence.agentProject($0.run, context: context).reading(.styled).text }
            == ["acme-api", "docs-site"])
        #expect(rows.map { Sentence.agentState($0.run, now: Day.now, context: context).text }
            == ["Working for 50 min", "Idle 17 min · active 55 min today"])
        #expect(rows.map { $0.totals.flatMap { Sentence.serviceTotals($0, context: context)?.text } }
            == ["14 services, 2 new · sent 3.4 MB", "2 services · sent 121 KB"])
    }

    @Test func `one agent with two sessions counts as one agent and as two sessions`() throws {
        let day = try TwoSessionsDay()
        #expect(day.first.id == day.second.id)
        #expect(day.first.session != day.second.session)
        #expect(day.first.name == day.second.name)
        #expect(day.scenario.actors.count == Day.scenario.actors.count + 1)
        #expect(Set(day.scenario.actors.map(\.id)) == Set(Day.scenario.actors.map(\.id)))

        let sessions = day.agents.reading(at: Day.now).sessions
        #expect(sessions.count == 5)
        #expect(Set(sessions.map(\.subject.session)).count == 5)
        #expect(Set(sessions.map(\.subject.id)).count == 4)
        #expect(try Sentence.agentsStatus(day.listed().runs.map(\.run), context: Activity.context)?.text
            == "2 agents are working. 2 are idle, and 1 bot is always on.")
    }

    // MARK: - Scopes and usual uploads

    @Test func `each session has a scope of its own, and the agent has no one scope`() throws {
        let day = try TwoSessionsDay()
        let guide = try SampleDayPolicy.make()
        let first = try #require(day.first.session.flatMap { day.policy.scope(of: $0) })
        let second = try #require(day.second.session.flatMap { day.policy.scope(of: $0) })
        #expect(first == guide.scope(of: day.first.id))
        #expect(second.owner == first.owner)
        #expect(second.project != nil && second.project != first.project)
        #expect(first.onNew == .scored && second.onNew == .stop)
        #expect(day.policy.admitted.policy.scopes == guide.admitted.policy.scopes + [second])
        #expect(day.policy.scope(of: day.first.id) == nil)
    }

    /// The policy engine has one usual upload for an agent. It is the least of its sessions', and one that is not known
    /// takes none away.
    @Test(arguments: [(nil, 30000), (5000, 5000), (90000, 30000)] as [(UInt64?, UInt64)])
    func `each session keeps its own usual upload`(_ usual: UInt64?, _ ofAgent: UInt64) throws {
        let day = try TwoSessionsDay(usualUpload: usual)
        #expect(day.first.session.flatMap { day.policy.usualUpload(of: $0) } == 30000)
        #expect(day.second.session.flatMap { day.policy.usualUpload(of: $0) } == usual)
        let claudeCode = try ActorRef.agent(key: AgentKey(rawValue: "claude-code"))
        #expect(day.policy.history(before: Day.now).usualUpload == [claudeCode: ofAgent])
    }

    /// The evaluator is given the two sessions and the policy, and finds each connection's scope by its session.
    @Test func `the evaluator gives each session's connections what the day states, by its own scope`() throws {
        let made = try TwoSessionsDay()
        let day = try EvaluatedDay(scenario: made.scenario)
        var decided: [SessionID: Int] = [:]
        for asked in day.asked {
            guard case let .session(flow) = asked.key.actor else { continue }
            let facts = made.activity.attribution.actors.first { $0.root.key == flow.root.process }
            let session = try #require(facts?.session)
            let given = try day.evaluation(of: asked)
            let stated = try day.stated(asked)
            #expect(given.decision.verdict == stated.verdict, "\(asked.label)")
            #expect(given.decision.reason == stated.reason, "\(asked.label)")
            #expect(given.decision.onNew == stated.onNew, "\(asked.label)")
            #expect(given.decision.scope == day.demo.scope(of: session)?.id, "\(asked.label)")
            decided[session, default: 0] += 1
        }
        #expect(decided.count == 5)
        #expect(try decided[#require(made.second.session)] == 13)
    }

    // MARK: - Reads, listeners and tools

    @Test func `a read is the session's that made it, and no signal of the other's hold`() throws {
        let day = try TwoSessionsDay()
        let reads = day.activity.sensitiveReads(through: Day.now)
        #expect(reads.map(\.thing) == [.awsCredentials, .sshKey])
        #expect(reads.map(\.subject) == [day.first, day.second])
        for (subject, thing) in [(day.first, SensitiveThing.awsCredentials), (day.second, .sshKey)] {
            let session = try #require(subject.session)
            let reading = try #require(day.agents.sessionReading(of: session, at: Day.now))
            guard case let .read(own, _) = reading.files else {
                Issue.record("the day's files are watched")
                continue
            }
            #expect(own.map(\.thing) == [thing])
        }
        let held = try SampleDayReview.connection(to: SampleDayReview.held).id
        let signals = try #require(day.policy.decision(of: held, through: Day.now)).signals.map(\.fact)
        #expect(signals.contains(.sensitiveRead(.awsCredentials, before: .seconds(12))))
    }

    @Test func `a listener is the session's that listens`() throws {
        let day = try TwoSessionsDay()
        let guide = try DemoAgentsTests.reading().sessions
        let sessions = day.agents.reading(at: Day.now).sessions
        #expect(sessions.first { $0.subject == day.first }?.exposure == .known(.none))
        #expect(sessions.first { $0.subject == day.second }?.exposure == .known(.anyDeviceOnYourNetwork))
        #expect(sessions.filter { $0.subject != day.second } == guide)
    }

    /// The first session ran git too, and a connection of the second's is not its.
    @Test func `a connection is its own session's, whatever the other ran`() throws {
        let day = try TwoSessionsDay()
        let records = Activity.records(day.activity.inputs(through: Day.now))
        let own = records.filter { $0.subject.session == day.second.session }
        #expect(Set(own.map(\.id)).count == 13)
        #expect(own.allSatisfy { $0.tool == .subjectItself })
    }

    // MARK: - Everybody else

    @Test func `the rest of the day is as it was`() throws {
        let day = try TwoSessionsDay()
        let guide = try Activity.make()
        let isRest = { (subject: Subject) in subject.session == nil || subject.session != day.second.session }
        #expect(Activity.everyRecord(day.activity.inputs(through: Day.now)).filter { isRest($0.subject) }
            == Activity.everyRecord(guide.inputs(through: Day.now)))
        #expect(day.activity.sessionStarts(through: Day.now).filter { isRest($0.subject) }
            == guide.sessionStarts(through: Day.now))
        #expect(day.activity.sensitiveReads(through: Day.now).filter { isRest($0.subject) }
            == guide.sensitiveReads(through: Day.now))
        let policy = try SampleDayPolicy.make()
        for connection in Day.scenario.connections {
            #expect(day.policy.decision(of: connection.id, through: Day.now)
                == policy.decision(of: connection.id, through: Day.now))
        }
        let (review, guides) = try (
            SampleDayReview.make(day.activity, scenario: day.scenario), SampleDayReview.make()
        )
        let asked = DemoHold.asked(in: day.scenario)
        #expect(review.holds(through: asked) == guides.holds(through: asked))
        #expect(review.queue(through: Day.now) == guides.queue(through: Day.now))
        #expect(review.sessions(at: Day.now).count == 5)
    }

    // MARK: - Broken tables

    @Test func `a table that names no session, or another agent's, is refused`() throws {
        var unknown = SampleTables()
        unknown.scopes.append(ScopeRow(session: TwoSessionsDay.part, preset: .codingAgent, learned: []))
        #expect(throws: DemoPolicyRefusal.incompleteRecord) {
            try SampleDayPolicy.make(scenario: DemoScenario(now: Day.now, tables: unknown))
        }
        var twice = SampleTables()
        twice.scopes.append(ScopeRow(session: .codex, preset: .codingAgent, learned: []))
        #expect(throws: DemoPolicyRefusal.incompleteRecord) {
            try SampleDayPolicy.make(scenario: DemoScenario(now: Day.now, tables: twice))
        }
        var anothers = SampleTables()
        anothers.reads = [SampleRead(actor: "Claude Code", session: .codex, thing: .sshKey, time: SampleDay.at(9, 0))]
        #expect(throws: DemoActivityRefusal.incompleteRecord) {
            try Activity.make(scenario: DemoScenario(now: Day.now, tables: anothers))
        }
        var shared = SampleTables()
        shared.actors.append(ActorRow(
            name: "Claude Code", kind: .agent, project: "docs-site", activity: .working, processes: [.claudeCode],
            registryKey: "claude-code"
        ))
        #expect(throws: DemoActivityRefusal.incompleteRecord) {
            try Activity.make(scenario: DemoScenario(now: Day.now, tables: shared))
        }
    }
}
