// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// After a change of registry file, an answer of no session is in doubt only while a session may have been missed: a
// walk stopped before launchd, or a process above ran, before the program it runs now, what the file in use calls an
// agent, or more programs than are kept (actors-and-agents §2, "An answer of no session has a rule of its own").

/// A world under a first file that does not know the other agent, and then under one that does.
struct FirstFile {
    static let first = EngineRegistry.matcher(other: false)
    static let second = EngineRegistry.matcher(sequence: 2)

    var world = EngineWorld()
    var engine: Engine
    var applied = 0

    init(_ file: AgentMatcher = Self.first, limits: SessionEngineLimits = .init()) {
        engine = Engine.fixture(registry: file, limits: limits)
    }

    /// Gives the engine what the world did, and settles.
    mutating func run() {
        engine.run(world, from: &applied)
        world.tick()
    }

    /// Runs these programs in a process's place, one moment after the other.
    mutating func exec(_ key: ProcessKey, _ programs: [EngineProgram]) {
        for program in programs {
            world.exec(key, program)
            run()
        }
    }

    /// Changes the file and settles.
    mutating func change(to file: AgentMatcher = Self.second) {
        engine.replaceRecognizer(file)
        engine.settle()
    }

    /// Whether an answer of no session is in doubt, or `nil` if the engine gives none, or one in a session.
    func doubt(_ key: ProcessKey) -> Bool? {
        guard let answer = engine.answer(for: key), answer.attribution.session == nil else { return nil }
        return answer.mayHaveLostSession
    }
}

@Suite("Session engine: no session after a change of registry file, by what the processes above ran")
struct SessionEngineReplacedProgramTests {
    /// What a shell opened before the change ran, one after the other, and whether what is under it stays in doubt.
    struct Row: CustomTestStringConvertible {
        var name: String
        /// The programs the process ran, the first when it started; the last one is what it runs at the change.
        var ran: [EngineProgram]
        var inDoubt: Bool
        var file = FirstFile.second

        var testDescription: String {
            name
        }
    }

    static let shells = ["/bin/bash", "/bin/sh", "/bin/dash", "/bin/ksh", "/bin/tcsh"].map {
        EngineProgram.platform($0)
    }

    static let rows = [
        Row(name: "a shell, and nothing else", ran: [.shell], inDoubt: false),
        Row(name: "a shell that started another in its place", ran: [.shell, .platform("/bin/bash")], inDoubt: false),
        Row(name: "an agent the file before did not know, then a shell", ran: [.otherAgent, .shell], inDoubt: true),
        Row(name: "a shell, that agent, then a shell", ran: [.shell, .otherAgent, .shell], inDoubt: true),
        Row(name: "that agent among others", ran: [.shell, .node, .otherAgent, .curl, .shell], inDoubt: true),
        Row(name: "four programs, no agent", ran: Array(shells.prefix(4)) + [.shell], inDoubt: false),
        Row(name: "five programs, no agent", ran: shells + [.shell], inDoubt: true),
        Row(
            name: "two programs, many times over",
            ran: [.shell, .node, .shell, .node, .shell, .node, .shell, .node, .shell, .node, .shell], inDoubt: false
        ),
        Row(
            name: "four programs and back to each",
            ran: Array(shells.prefix(4)) + Array(shells.prefix(4)) + [.shell], inDoubt: false
        ),
        Row(name: "a shell whose signature was read late", ran: [EngineProgram.shell.unread, .shell], inDoubt: false),
        Row(
            name: "that agent, replaced before its signature was read",
            ran: [EngineProgram.otherAgent.unread, .shell], inDoubt: false
        ),
        Row(
            name: "that agent, replaced once its signature was read",
            ran: [EngineProgram.otherAgent.unread, .otherAgent, .shell], inDoubt: true
        ),
        Row(
            name: "a file at an agent's path, replaced before its signature was read",
            ran: [EngineProgram.atTheAgentsPath.unread, .shell], inDoubt: true,
            file: EngineRegistry.matcher(sequence: 2, agentPath: true)
        ),
        Row(
            name: "a file at an agent's path, whose signature showed another team's program: the stated limit",
            ran: [EngineProgram.atTheAgentsPath.unread, .atTheAgentsPath, .shell], inDoubt: false,
            file: EngineRegistry.matcher(sequence: 2, agentPath: true)
        ),
        Row(
            name: "the other agent, then another team's program at its path",
            ran: [
                .otherAgent,
                EngineProgram(path: EngineProgram.otherAgent.path, signing: EngineProgram.atTheAgentsPath.signing),
            ],
            inDoubt: true
        ),
        Row(name: "a program that cannot be read, then a shell", ran: [.unreadable, .shell], inDoubt: false),
        Row(name: "that agent, then one that cannot be read", ran: [.otherAgent, .unreadable], inDoubt: true),
        Row(
            name: "that agent, and the file after does not know it either",
            ran: [.otherAgent, .shell], inDoubt: false, file: EngineRegistry.matcher(sequence: 2, other: false)
        ),
    ]

    @Test(arguments: rows)
    func `a tool under a process opened before the change, by what the process ran`(row: Row) throws {
        var run = FirstFile()
        let shell = try run.world.start(600, #require(row.ran.first))
        let before = run.world.start(601, .curl, parent: shell)
        run.run()
        run.exec(shell, Array(row.ran.dropFirst()))
        #expect(run.doubt(before) == false && run.doubt(shell) == false)

        run.change(to: row.file)
        run.world.tick()
        let after = run.world.start(602, .curl, parent: shell)
        run.run()

        #expect([shell, before, after].map { run.doubt($0) } == [row.inDoubt, row.inDoubt, row.inDoubt])
        // Whatever is in doubt, nobody is said to be in a session nobody saw.
        #expect(run.engine.sessions.isEmpty)
    }

    @Test func `after a new file, a program in a terminal opened before it is known to be in no session`() {
        var run = FirstFile()
        let terminal = run.world.start(500, .terminal)
        let login = run.world.start(501, .platform("/usr/bin/login"), parent: terminal)
        let shell = run.world.start(502, .shell, parent: login)
        run.run()
        run.change()
        run.world.tick()
        let tool = run.world.start(503, .curl, parent: shell)
        run.run()
        #expect([terminal, login, shell, tool].map { run.doubt($0) } == [false, false, false, false])
    }

    @Test func `a program an agent became after the change is in its session, and nothing below it is in doubt`() {
        // The new file saw the agent run, so its session is remembered: what the shell left hides nothing.
        var run = FirstFile()
        let shell = run.world.start(600, .shell)
        run.run()
        run.change()
        run.world.tick()
        run.exec(shell, [.otherAgent, .shell])
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        let session = engineRoot(shell, EngineRegistry.otherAgent)
        #expect(run.engine.answer(for: tool)?.attribution.session == session)
        #expect(run.engine.answer(for: tool)?.mayHaveLostSession == false)
    }

    @Test func `what a process started after the change left puts nothing in doubt, since only the new file read it`() {
        var run = FirstFile()
        run.world.start(500, .terminal)
        run.run()
        run.change()
        run.world.tick()
        // More programs than are kept; and, a stated limit, an agent replaced within the moment it was reported in.
        let shell = run.world.start(600, .shell)
        run.run()
        run.exec(shell, Self.shells + [.shell])
        #expect(!run.engine.table.past(of: shell).isWhole)
        let brief = run.world.start(610, .otherAgent)
        run.exec(brief, [.shell])
        let tools = [run.world.start(601, .curl, parent: shell), run.world.start(611, .curl, parent: brief)]
        run.run()
        #expect((tools + [shell, brief]).map { run.doubt($0) } == [false, false, false, false])
    }

    @Test func `an exec in the change's very moment is resolved under the new file, whatever comes first`() {
        for execFirst in [true, false] {
            var run = FirstFile()
            let shell = run.world.start(600, .otherAgent)
            run.run()
            run.world.exec(shell, .shell)
            if execFirst {
                run.engine.apply(run.world.events[run.applied])
                run.engine.replaceRecognizer(FirstFile.second)
            } else {
                run.engine.replaceRecognizer(FirstFile.second)
                run.engine.apply(run.world.events[run.applied])
            }
            run.engine.settle()
            // The agent ran under the file before alone, so the new file never saw it run.
            #expect(run.doubt(shell) == true)
        }
    }

    @Test(arguments: [false, true])
    func `a program replaced while the engine was behind counts, since both were seen`(secondOpening: Bool) throws {
        var run = FirstFile()
        let shell = run.world.start(600, .otherAgent)
        let other = run.world.start(610, .node)
        run.run()
        let lastSeen = try #require(run.engine.table.latest)
        run.world.exec(shell, .shell)
        run.world.exec(other, .shell)
        if secondOpening {
            run.engine.beginOpening(after: .sourceFailed)
        } else {
            try run.engine.apply(.gap(#require(ObservationGap(
                from: lastSeen, to: run.world.time, reason: .subscriberFellBehind
            ))))
        }
        for key in [shell, other] {
            try run.engine.apply(.appeared(#require(run.world.records[key])))
        }
        run.engine.apply(.resynchronized)
        run.applied = run.world.events.count
        run.world.tick()
        run.world.start(620, .curl)
        run.run()
        #expect(!run.engine.isInRun)
        #expect(run.doubt(shell) == false)

        run.change()
        #expect(run.doubt(shell) == true)
        #expect(run.doubt(other) == false)
    }

    @Test func `after each of two changes, what counts is the file in use`() {
        var run = FirstFile()
        let shell = run.world.start(600, .otherAgent)
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        run.exec(shell, [.shell])
        run.change()
        #expect(run.doubt(tool) == true)
        run.change(to: EngineRegistry.matcher(sequence: 3, other: false))
        // The tool runs, so its answer is a new one: the third file finds nothing the shell left.
        #expect(run.doubt(tool) == false)
        // Two at once: only the last one is ever asked.
        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 4, other: false))
        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 5))
        run.engine.settle()
        #expect(run.doubt(tool) == true)
    }

    @Test func `a root whose chain was let go puts every new chain in doubt, and no answer of no session`() {
        // A memory of three, and a process that runs five agents, one after the other: past three chains kept for their
        // root alone, the memory lets one go. It drops no process, and the registry file never changes.
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 3
        var run = FirstFile(EngineRegistry.matcher(agentPath: true), limits: limits)
        let copy = EngineProgram(path: EngineProgram.agent.path, signing: EngineProgram.pathAgent.signing)
        let shell = run.world.start(600, .shell)
        let root = run.world.start(700, .agent)
        run.run()
        run.exec(root, [.otherAgent, .pathAgent, .bot])
        #expect(!run.engine.memory.mayHaveLostSessions)
        run.exec(root, [copy])
        #expect(run.engine.memory.mayHaveLostSessions)
        #expect(run.engine.memory.evictions == 0)

        let tool = run.world.start(601, .curl, parent: shell)
        let unknown = run.world.start(610, .curl, unknownParent: true)
        let agent = run.world.start(710, .agent)
        run.run()
        #expect([shell, tool, unknown].map { run.doubt($0) } == [false, false, false])
        #expect(run.engine.session(agent)?.chain == SessionChain(sessions: [], leftOut: 0, isComplete: false))
    }

    @Test func `a memory that dropped a process puts every answer of no session in doubt, with or without a change`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var run = FirstFile(limits: limits)
        let shell = run.world.start(600, .shell)
        run.run()
        for pid in Int32(700) ..< 703 {
            run.world.start(pid, .agent)
        }
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        #expect(run.engine.memory.evictions > 0)
        #expect(run.doubt(tool) == true)
        // The shell's own answer was given before the drop, and stands until it is worked out again.
        #expect(run.doubt(shell) == false)
        run.change()
        #expect(run.doubt(tool) == true && run.doubt(shell) == true)
    }
}
