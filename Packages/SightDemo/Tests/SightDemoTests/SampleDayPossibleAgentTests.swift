// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// aider, the sample day's one possible agent (B6, C5): a program that runs, what it ran and where it connected, stated
/// so that its evidence can be read from the streams, and so that it is never called an agent and asks for no review.
struct SampleDayPossibleAgentTests {
    static let scenario = Day.scenario

    static func aider() throws -> DemoActor {
        try #require(DemoScenarioTests.actor(named: "aider"))
    }

    /// Its own process, as the process stream has it at 10:02.
    static func program() throws -> ObservedProcess {
        let key = try #require(aider().processes.first)
        return try #require(scenario.processes.first { $0.key == key })
    }

    /// The programs it started, in the order they started, by what the process stream says of their parent.
    static func started() throws -> [ObservedProcess] {
        let parent = try program().key
        return scenario.processes.filter { $0.parent == .known(parent) }.sorted { $0.firstSeen < $1.firstSeen }
    }

    /// Every change of its connections, as the timeline's inputs.
    static func records(registry: AgentRegistry? = Bundled.registry) throws -> [ConnectionActivity] {
        let id = try aider().id
        return try Activity.records(Activity.make(registry: registry).inputs(through: Day.now))
            .filter { $0.subject.id == id }
    }

    // MARK: - What it is

    @Test func `it is the one possible agent, with no session, no project and no state of an agent's`() throws {
        #expect(Self.scenario.actors.filter { $0.kind == .possibleAgent }.map(\.name.untrusted) == ["aider"])
        let aider = try Self.aider()
        #expect(aider.project == nil)
        #expect(aider.activity == .notTracked)
        for record in try Self.records() {
            #expect(record.subject.kind == .possibleAgent)
            #expect(record.subject.session == nil)
            #expect(record.subject.basis.sessionRootRunning == nil)
            #expect(record.subject.account == .person)
        }
        let starts = try Activity.make().sessionStarts(through: Day.now)
        #expect(!starts.contains { $0.subject.id == aider.id })
    }

    /// The registry does not list it, or it would be an agent: its name is the program's, as observed.
    @Test func `it is named as observed, by no registry entry`() throws {
        let registry = try #require(Bundled.registry)
        #expect(!registry.entries.contains { $0.name.untrusted.lowercased().contains("aider") })
        for given in [registry, nil] {
            let records = try Self.records(registry: given)
            #expect(!records.isEmpty)
            #expect(records.allSatisfy { $0.subject.name == .observed(ObservedString("aider")) })
            #expect(records.allSatisfy { $0.subject.basis.rule == nil })
        }
    }

    // MARK: - Its processes

    /// It is stated as a program of its own: no interpreter runs it, and the day makes up no path or signature for it.
    @Test func `it started the day before, on its own, and still runs at 10:02`() throws {
        let program = try Self.program()
        #expect(program.name == .known(ObservedString("aider")))
        #expect(program.firstSeen < Self.scenario.dayStart)
        #expect(program.firstSeen >= Self.scenario.dayStart.addingTimeInterval(-86400))
        #expect(program.exit == nil)
        #expect(program.parent == .unknown(.notReported))
        #expect(program.responsible == .known(program.key))
        #expect(program.ownerUserID == .known(DemoScenario.personUserID))
        for process in try [program] + Self.started() {
            #expect(process.executablePath == .unknown(.notReported))
            #expect(process.workingDirectory == .unknown(.notReported))
            #expect(process.signing == .unknown(.notReported))
        }
    }

    @Test func `it ran git, pytest and a shell, which ended and made no connection`() throws {
        let started = try Self.started()
        #expect(started.map { $0.name.knownValue?.untrusted } == ["git", "pytest", "zsh"])
        #expect(try Self.aider().processes == [Self.program().key] + started.map(\.key))
        #expect(started.allSatisfy { $0.exit != nil && $0.ownerUserID == .known(DemoScenario.personUserID) })
        let connected = Set(Self.scenario.connections.map(\.process))
        #expect(!started.contains { connected.contains(.known($0.key)) })
    }

    @Test func `its process numbers are no other's, in the day or in the usage table`() throws {
        let own = try ([Self.program()] + Self.started()).map(\.key.pid)
        #expect(Set(own).count == 4)
        let others = Self.scenario.processes.map(\.key.pid).filter { !own.contains($0) }
        #expect(others.count == Self.scenario.processes.count - own.count)
        let used = SampleUsage.apps.flatMap(\.processes).filter { $0.name != "aider" }.map(\.pid)
        #expect(Set(own).isDisjoint(with: others + used))
    }

    /// It runs at 10:02, so the list of what uses the most has it, as a tool outside any app, and the programs it ran,
    /// which have ended, are not there.
    @Test func `the usage table has it with its key, a row of its own`() throws {
        let snapshot = SampleUsage.snapshot(for: Self.scenario)
        let program = try Self.program()
        let used = try #require(snapshot.process(program.key))
        #expect(used.name == program.name)
        #expect(used.app == nil)
        #expect(snapshot.groups.filter { $0.processes.contains(program.key) }.map(\.processes) == [[program.key]])
        #expect(try Self.started().allSatisfy { snapshot.process($0.key) == nil })
    }

    // MARK: - Its evidence

    /// What a program is proposed on (actors-and-agents §5), all within ten minutes: it is no browser, it connected to
    /// a model provider, and it started a shell, or three programs.
    @Test func `it meets what a possible agent is proposed on, within ten minutes`() throws {
        let row = try #require(SampleDay.actorRows.first { $0.name == "aider" })
        #expect(!row.isBrowser)
        let records = try Self.records()
        #expect(!records.isEmpty)
        #expect(records.allSatisfy { $0.destination.category?.rawValue == DestinationCategory.modelProviders.rawValue })
        let started = try Self.started()
        #expect(Set(started.compactMap { $0.name.knownValue?.untrusted }).count >= 3)
        let times = records.map(\.firstSeen) + started.map(\.firstSeen)
        let (first, last) = try (#require(times.min()), #require(times.max()))
        #expect(last.timeIntervalSince(first) <= 600)
    }

    /// The evidence as B6 and C5 word it, made from the two streams. They do not say what the program could be known
    /// by, so that is stated: its signature, for which C5 offers its four answers. C5 draws two tools, git and pytest;
    /// the shell is the third here.
    @Test func `its evidence, read from the streams, is accepted and reads as the frames`() throws {
        let record = try #require(Self.records().last)
        let program = try Self.program()
        let evidence = try PossibleAgentEvidence(
            program: record.subject,
            running: .known(program.exit == nil),
            provider: record.destination,
            tools: Self.started().compactMap(\.name.knownValue),
            moreTools: 0,
            knownBy: .signature
        )
        let context = Activity.context
        #expect(Sentence.possibleAgentName(evidence, context: context).text == "aider")
        #expect(
            Sentence.possibleAgentCaption(evidence).text == "Talks to a model provider and runs other tools."
        )
        #expect(Sentence.classifyTitle(evidence, context: context).text == "Is aider an AI agent?")
        #expect(Sentence.classifyEvidence(evidence, context: context).map(\.text) == [
            "It talks to a model provider (Anthropic).",
            "It runs other tools: git, pytest, zsh.",
        ])
    }

    // MARK: - Nothing to review

    /// It has no scope, as an app has none, and Anthropic is no new destination for it: it started the day before.
    @Test func `its connections passed with no scope, and none is a first contact`() throws {
        for record in try Self.records() {
            #expect(record.verdict == .pass && record.reason == .noScope)
            #expect(record.hold == nil)
            #expect(record.firstContact.forActor == .known(false))
            #expect(record.firstContact.forMac == .known(false))
        }
    }

    /// What a person is asked to look at is as it was without it: the telemetry that was new, and the upload kept
    /// stopped, both Claude Code's.
    @Test func `the day's connections to look at are the two there were, neither of them its`() throws {
        let marked = try Activity.records(Activity.make().inputs(through: Day.now)).filter { record in
            record.verdict != .pass || record.hold != nil || record.firstContact.forActor == .known(true)
        }
        #expect(Set(marked.map(\.id)).count == 2)
        let tools: [ConnectionActivity.Tool] = [.named(ObservedString("npx")), .named(ObservedString("curl"))]
        #expect(marked.allSatisfy { tools.contains($0.tool) })
        let claudeCode = try #require(DemoScenarioTests.actor(named: "Claude Code"))
        #expect(marked.allSatisfy { $0.subject.id == claudeCode.id })
    }

    /// Its rows stood after every other in each table, so no other actor's or connection's identifier moved when it
    /// joined the day. After it came Claude Code's second session (M2-41), which made no connection that was not there.
    @Test func `its rows are the last of the actors, but for a later session's, and of the connections`() throws {
        #expect(try Self.scenario.actors.suffix(2)
            == [Self.aider(), #require(DemoScenarioTests.actor(named: "Claude Code", in: "storefront-web"))])
        let own = try Set(Self.records().map(\.id))
        #expect(own.count == 3)
        #expect(Set(Self.scenario.connections.suffix(3).map(\.id)) == own)
    }
}
