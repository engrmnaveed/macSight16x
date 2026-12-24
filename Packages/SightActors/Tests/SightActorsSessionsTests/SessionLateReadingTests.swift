// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// A program is reported at once and its signature read later. What it started meanwhile was answered as if it ran no
// agent; once it is read, those answers are the ones they would have been (actors-and-agents §4, "Members").

/// Made-up processes, each looked at in a moment of its own.
struct LateReadings {
    var run: FirstFile

    init(limits: SessionEngineLimits = .init()) {
        run = FirstFile(EngineRegistry.matcher(), limits: limits)
    }

    /// Starts a process and looks at it.
    mutating func start(
        _ pid: Int32,
        _ program: EngineProgram,
        under parent: ProcessKey? = nil,
        responsible: ProcessKey? = nil
    ) -> ProcessKey {
        let key = run.world.start(pid, program, parent: parent, responsible: responsible)
        run.run()
        return key
    }

    /// Reports another program in a process's place, or the signature of the one it runs.
    mutating func report(_ key: ProcessKey, _ program: EngineProgram) {
        run.exec(key, [program])
    }

    mutating func exit(_ key: ProcessKey) {
        run.world.exit(key)
        run.run()
    }

    func answer(_ key: ProcessKey) -> ProcessAnswer? {
        run.engine.answer(for: key)
    }

    /// The session a process's answer names.
    func session(_ key: ProcessKey) -> SessionRoot? {
        answer(key)?.attribution.session
    }

    /// The session of this root, as the engine keeps it.
    func kept(_ key: ProcessKey, _ agent: AgentKey = EngineRegistry.agent) -> AgentSession? {
        run.engine.session(key, agent)
    }
}

@Suite("Session engine: what a program started before its signature was read")
struct SessionLateReadingTests {
    @Test func `a child and its own child are in the agent's session once it is read`() {
        var world = LateReadings()
        let agent = world.start(700, EngineProgram.agent.unread)
        let shell = world.start(701, .shell, under: agent)
        let tool = world.start(702, .curl, under: shell)
        #expect(world.session(shell) == nil)
        #expect(world.session(tool) == nil)

        world.report(agent, .agent)

        for key in [shell, tool] {
            #expect(world.session(key) == engineRoot(agent))
            #expect(world.answer(key)?.rootProgram == EngineProgram.agent.ofASession)
        }
        #expect(world.kept(agent)?.counts.joined == 2)
        #expect(world.kept(agent)?.counts.membersRunning == 2)
    }

    @Test func `one that came into an outer session through the agent leaves it`() {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let agent = world.start(701, EngineProgram.agent.unread, under: outer)
        let tool = world.start(702, .curl, under: agent)
        let own = world.start(703, .curl, under: outer)
        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.otherAgent))

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.kept(agent)?.chain.sessions == [engineRoot(outer, EngineRegistry.otherAgent)])
        #expect(world.kept(agent)?.counts.joined == 1)
        // The agent joined the outer session and began its own; the tool never was in the outer one.
        #expect(world.session(own) == engineRoot(outer, EngineRegistry.otherAgent))
        #expect(world.kept(outer, EngineRegistry.otherAgent)?.counts.joined == 2)
        #expect(world.kept(outer, EngineRegistry.otherAgent)?.counts.membersRunning == 1)
    }

    @Test func `what was there before the process began to run the agent stays where it is`() {
        var world = LateReadings()
        let shell = world.start(700, .shell)
        let before = world.start(701, .node, under: shell)
        world.report(shell, EngineProgram.agent.unread)
        let after = world.start(702, .curl, under: shell)
        let late = world.start(703, .curl, under: before)

        world.report(shell, .agent)

        #expect(world.session(before) == nil)
        #expect(world.session(after) == engineRoot(shell))
        // As it is when the program is known at once: a walk up from it meets the agent.
        #expect(world.session(late) == engineRoot(shell))
    }

    @Test func `in an outer session too, and with it what it starts`() {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let shell = world.start(701, .shell, under: outer)
        let before = world.start(702, .node, under: shell)
        world.report(shell, EngineProgram.agent.unread)
        let after = world.start(703, .curl, under: shell)
        let late = world.start(704, .curl, under: before)

        world.report(shell, .agent)

        let outerRoot = engineRoot(outer, EngineRegistry.otherAgent)
        #expect(world.session(before) == outerRoot)
        #expect(world.session(late) == outerRoot)
        #expect(world.session(after) == engineRoot(shell))
    }

    @Test func `what a program started that was left before it was read stays where it is`() {
        var world = LateReadings()
        let process = world.start(700, EngineProgram.otherAgent.unread)
        let tool = world.start(701, .curl, under: process)
        world.report(process, EngineProgram.agent.unread)

        world.report(process, .agent)

        #expect(world.session(tool) == nil)
        #expect(world.answer(tool)?.awaitsSignature == false)
    }

    @Test func `one that has exited since is in the session it was in`() {
        var world = LateReadings()
        let agent = world.start(700, EngineProgram.agent.unread)
        let tool = world.start(701, .curl, under: agent)
        world.exit(tool)

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.kept(agent)?.counts.joined == 1)
        #expect(world.kept(agent)?.counts.membersRunning == 0)
    }

    @Test func `one whose parent the table let go of is found all the same`() {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let agent = world.start(700, EngineProgram.agent.unread)
        let shell = world.start(701, .shell, under: agent)
        let tool = world.start(702, .curl, under: shell)
        let other = world.start(703, .curl)
        world.exit(shell)
        world.exit(other)
        #expect(world.run.engine.table.process(shell) == nil)

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
    }

    @Test func `an agent started below keeps its session, whose chain may be incomplete, and what is in it`() throws {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.otherAgent.unread)
        let agent = world.start(701, .agent, under: above)
        let tool = world.start(702, .curl, under: agent)
        #expect(world.kept(agent)?.chain.isComplete == true)

        world.report(above, .otherAgent)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(tool) == engineRoot(agent))
        let chain = try #require(world.kept(agent)?.chain)
        #expect(chain.sessions.isEmpty)
        #expect(!chain.isComplete)
        #expect(world.answer(agent)?.attribution.enclosing == chain)
        #expect(world.answer(tool)?.attribution.enclosing == chain)
        #expect(world.kept(above, EngineRegistry.otherAgent)?.counts.joined == 0)
    }

    /// Two agents, one below the other, a tool below both, and the order in which the two are read.
    @Test(arguments: [[700, 701], [701, 700]] as [[Int32]])
    func `of two agents read one after the other, each has what it started`(order: [Int32]) {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.otherAgent.unread)
        let inner = world.start(701, EngineProgram.agent.unread, under: outer)
        let outerTool = world.start(702, .curl, under: outer)
        let innerTool = world.start(703, .curl, under: inner)

        for pid in order {
            world.report(pid == 700 ? outer : inner, pid == 700 ? .otherAgent : .agent)
        }

        #expect(world.session(outerTool) == engineRoot(outer, EngineRegistry.otherAgent))
        #expect(world.session(innerTool) == engineRoot(inner))
        let chain = world.kept(inner)?.chain
        #expect(chain == (order.first == 700 ? SessionChain(
            sessions: [engineRoot(outer, EngineRegistry.otherAgent)], leftOut: 0, isComplete: true
        ) : SessionChain(sessions: [], leftOut: 0, isComplete: false)))
    }

    @Test func `read in one moment, they are too`() {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.otherAgent.unread)
        let inner = world.start(701, EngineProgram.agent.unread, under: outer)
        let tool = world.start(702, .curl, under: inner)

        world.run.world.exec(inner, .agent)
        world.run.world.exec(outer, .otherAgent)
        world.run.run()

        #expect(world.session(tool) == engineRoot(inner))
        #expect(world.kept(inner)?.chain.sessions == [engineRoot(outer, EngineRegistry.otherAgent)])
        #expect(world.kept(inner)?.chain.isComplete == true)
        #expect(world.kept(inner)?.replaced == engineRoot(outer, EngineRegistry.otherAgent))
    }

    /// A walk up from the tool goes past the shell, which another agent replaces at that very moment. Its session is
    /// found once both agents above it have theirs, so it lists both.
    @Test func `read in one moment, both are in the chain of one that begins below them just then`() {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.otherAgent.unread)
        let inner = world.start(701, EngineProgram.agent.unread, under: outer)
        let shell = world.start(702, .shell, under: inner)
        let tool = world.start(703, .curl, under: shell)

        world.run.world.exec(outer, .otherAgent)
        world.run.world.exec(inner, .agent)
        world.run.world.exec(shell, .bot)
        world.run.run()

        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.bot))
        #expect(world.kept(shell, EngineRegistry.bot)?.chain == SessionChain(
            sessions: [engineRoot(outer, EngineRegistry.otherAgent), engineRoot(inner)], leftOut: 0, isComplete: true
        ))
        #expect(world.kept(shell, EngineRegistry.bot)?.replaced == engineRoot(inner))
        #expect(world.session(tool) == engineRoot(inner))
    }

    /// The shell began a session of its own after the tool it had started was asked about, and the tool came into that
    /// one when it was asked about again. It was in the inner agent's all along.
    @Test func `read in one moment, both move one that was in a session begun between them and it`() {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.otherAgent.unread)
        let inner = world.start(701, EngineProgram.agent.unread, under: outer)
        let shell = world.start(702, .shell, under: inner)
        let tool = world.start(703, .curl, under: shell)
        world.report(shell, .bot)
        world.report(tool, .node)
        #expect(world.session(tool) == engineRoot(shell, EngineRegistry.bot))

        world.run.world.exec(outer, .otherAgent)
        world.run.world.exec(inner, .agent)
        world.run.run()

        #expect(world.session(tool) == engineRoot(inner))
        #expect(world.kept(inner)?.counts.joined == 1)
        #expect(world.kept(shell, EngineRegistry.bot)?.counts.joined == 0)
        #expect(world.kept(shell, EngineRegistry.bot)?.chain.isComplete == false)
    }

    @Test func `past a program that turns out to be no agent, the one above it still decides`() {
        var world = LateReadings()
        let agent = world.start(700, EngineProgram.agent.unread)
        let shell = world.start(701, EngineProgram.shell.unread, under: agent)
        let tool = world.start(702, .curl, under: shell)
        world.report(shell, .shell)
        #expect(world.session(tool) == nil)
        #expect(world.answer(tool)?.awaitsSignature == true)

        world.report(agent, .agent)

        #expect(world.session(shell) == engineRoot(agent))
        #expect(world.session(tool) == engineRoot(agent))
    }

    @Test func `a process moved by one reading, with news of its own at that moment, takes what it started along`() {
        var world = LateReadings()
        let outer = world.start(700, .pathAgent)
        let agent = world.start(701, EngineProgram.agent.unread, under: outer)
        // Read as the outer session's own agent, it joined that session. It was in the one between all along.
        let inner = world.start(702, .pathAgent, under: agent)
        let tool = world.start(703, .curl, under: inner)
        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.pathAgent, rule: .executablePath))

        world.run.world.exec(agent, .agent)
        world.run.world.exit(inner)
        world.run.run()

        #expect(world.session(inner) == engineRoot(inner, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(world.session(tool) == engineRoot(inner, EngineRegistry.pathAgent, rule: .executablePath))
    }
}

extension SessionLateReadingTests {
    @Test func `the final record can bring the signature, and what is left running is in the ended session`() {
        var world = LateReadings()
        let agent = world.start(700, EngineProgram.agent.unread)
        let tool = world.start(701, .curl, under: agent)
        world.run.world.records[agent]?.signing = EngineProgram.agent.signing

        world.exit(agent)

        #expect(world.session(tool) == engineRoot(agent))
        // It began and ended unseen, so it is never claimed as a session that was watched.
        #expect(world.run.engine.sessions.isEmpty)
    }

    @Test func `one read as the agent of the session it is in brings what it started into it`() {
        var world = LateReadings()
        let shell = world.start(700, .shell)
        let below = world.start(701, EngineProgram.agent.unread, under: shell)
        let tool = world.start(702, .curl, under: below)
        world.report(shell, .agent)

        world.report(below, .agent)

        #expect(world.session(below) == engineRoot(shell))
        #expect(world.session(tool) == engineRoot(shell))
    }

    /// It came into the session above it by news of its own before it was read, so the reading changes nothing of its
    /// own answer. What it started before that ran below the agent all the same.
    @Test func `one read in the session it is in already brings what it started before into it`() throws {
        var world = LateReadings()
        let shell = world.start(700, .shell)
        let below = world.start(701, EngineProgram.agent.unread, under: shell)
        let tool = world.start(702, .curl, under: below)
        let early = world.start(703, .otherAgent, under: below)
        world.report(shell, .agent)
        world.run.world.chdir(below, "/Users/example/dev/other")
        world.run.run()
        let later = world.start(704, .otherAgent, under: below)
        #expect(world.session(below) == engineRoot(shell))
        #expect(world.session(tool) == nil)

        world.report(below, .agent)

        #expect(world.session(tool) == engineRoot(shell))
        // The chain of an agent it started before lacks the session; that of one it started since names it.
        #expect(try #require(world.kept(early, EngineRegistry.otherAgent)?.chain).isComplete == false)
        let chain = try #require(world.kept(later, EngineRegistry.otherAgent)?.chain)
        #expect(chain.sessions == [engineRoot(shell)])
        #expect(chain.isComplete)
        #expect(world.kept(shell)?.counts.joined == 2)
    }

    @Test func `an agent found by its path and read as another by its signature takes what it started along`() {
        var world = LateReadings()
        let place = EngineProgram(path: EngineProgram.pathAgent.path, signing: EngineProgram.agent.signing)
        let agent = world.start(700, place.unread)
        let tool = world.start(701, .curl, under: agent)
        #expect(world.session(tool) == engineRoot(agent, EngineRegistry.pathAgent, rule: .executablePath))

        world.report(agent, place)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(tool) == engineRoot(agent))
    }

    @Test func `one that came into an inner session while the agent above was not read goes to that agent`() {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.otherAgent.unread)
        let shell = world.start(701, .shell, under: above)
        let old = world.start(702, .node, under: shell)
        world.report(shell, .agent)
        // Asked again, it follows the shell; known at once, it would have been in the session above all along.
        world.run.world.chdir(old, "/Users/example/dev/other")
        world.run.run()
        #expect(world.session(old) == engineRoot(shell))

        world.report(above, .otherAgent)

        #expect(world.session(old) == engineRoot(above, EngineRegistry.otherAgent))
        #expect(world.session(shell) == engineRoot(shell))
    }
}
