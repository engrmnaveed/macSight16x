// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What came into its session through a shell goes with that shell when a program above is read late (actors-and-agents
/// §4, "Members"): the engine notes when a walk went past the shell, and what is below keeps what the shell passed on
/// when the shell goes on to a session of its own.
@Suite("Session engine: a late reading, and what was asked through a process between")
struct SessionLateReadingPassedTests {
    /// A walk went past the shell while the program above it ran, and would have brought it into that one's session.
    /// So a tool started later is there too, though it found the session of one that began between them since, and
    /// though the shell itself runs an agent by the time the program is read.
    @Test func `one that came through a shell a walk went past goes with it, also once the shell runs an agent`() {
        var world = LateReadings()
        let agent = world.start(700, .shell)
        let between = world.start(701, .shell, under: agent)
        let shell = world.start(702, .shell, under: between)
        world.report(agent, EngineProgram.agent.unread)
        _ = world.start(703, .curl, under: shell)
        world.report(between, .otherAgent)
        let tool = world.start(704, .curl, under: shell)
        world.report(shell, .bot)
        #expect(world.session(tool) == engineRoot(between, EngineRegistry.otherAgent))

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.bot))
    }

    /// The shell came into the outer session before the program between them began to run, and the tool through the
    /// shell. The outer program is read in the very moment the shell goes on to a session of its own. What began
    /// between them after the shell came is still none of the tool's.
    @Test func `one moved while the shell above it begins a session goes no further up than the shell did`() {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.agent.unread)
        let between = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: between)
        world.report(between, EngineProgram.otherAgent.unread)
        let tool = world.start(703, .curl, under: shell)

        world.run.world.exec(outer, .agent)
        world.run.world.exec(shell, .bot)
        world.run.run()
        #expect(world.session(tool) == engineRoot(outer))

        world.report(between, .otherAgent)

        #expect(world.session(between) == engineRoot(between, EngineRegistry.otherAgent))
        #expect(world.session(tool) == engineRoot(outer))
        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.bot))
    }

    /// A stated limit: an agent process is read only after the one above it has run the same agent, so it joins that
    /// one's session, where it would have had its own, and its tool with it. The tool's answer is final. That one runs
    /// another agent by now, not read yet. Once it is, the process begins a session of its own, and the tool stays.
    @Test func `one that joined a session with an agent below its root stays once that agent begins its own`() {
        var world = LateReadings()
        let above = world.start(700, .shell)
        let agent = world.start(701, EngineProgram.otherAgent.unread, under: above)
        let tool = world.start(702, .curl, under: agent)
        world.report(above, .otherAgent)
        world.report(above, EngineProgram.agent.unread)
        world.report(agent, .otherAgent)
        for key in [agent, tool] {
            #expect(world.session(key) == engineRoot(above, EngineRegistry.otherAgent))
        }
        #expect(world.answer(tool)?.awaitsSignature == false)

        world.report(above, .agent)

        #expect(world.session(above) == engineRoot(above))
        #expect(world.session(agent) == engineRoot(agent, EngineRegistry.otherAgent))
        #expect(world.session(tool) == engineRoot(above, EngineRegistry.otherAgent))
    }

    /// The shell is from before both programs above it. A walk from a tool goes past it while only the outer one runs,
    /// and it is asked about again once the inner one does too: it was in the outer session by then. Whichever of the
    /// two is read first.
    @Test(arguments: [true, false])
    func `one a walk went past before a nearer program began stays with the outer one`(outerFirst: Bool) {
        var world = LateReadings()
        let outer = world.start(700, .shell)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(outer, EngineProgram.otherAgent.unread)
        let tool = world.start(703, .curl, under: shell)
        world.report(inner, EngineProgram.agent.unread)
        world.report(shell, .node)

        for (key, program) in outerFirst ? [(outer, EngineProgram.otherAgent), (inner, .agent)]
            : [(inner, .agent), (outer, .otherAgent)]
        {
            world.report(key, program)
        }

        #expect(world.session(inner) == engineRoot(inner))
        for key in [shell, tool] {
            #expect(world.session(key) == engineRoot(outer, EngineRegistry.otherAgent))
        }
    }

    /// A limit the document states (§4, "Stated limits of the correction"): the shell was there before both programs
    /// above it, and was asked about, or gone past, while only the outer one ran and again once the inner one did. The
    /// moment between is not noted, so it is named in the inner one's session, or kept there by the memory alone, where
    /// it was in the outer one's. The tool asked about in that moment itself is told right.
    @Test(arguments: [true, false], [true, false])
    func `one asked about more often than is noted goes to the inner program`(outerFirst: Bool, isAsked: Bool) {
        var world = LateReadings()
        // The program it ran before the agent was not read either: that is when the first moment is noted.
        let outer = world.start(700, EngineProgram.node.unread)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(outer, EngineProgram.otherAgent.unread)
        let tool = world.start(703, .curl, under: shell)
        if isAsked {
            world.report(shell, .node)
        }
        world.report(inner, EngineProgram.agent.unread)
        _ = world.start(704, .curl, under: shell)
        if isAsked {
            world.report(shell, .curl)
        }

        for (key, program) in outerFirst ? [(outer, EngineProgram.otherAgent), (inner, .agent)]
            : [(inner, .agent), (outer, .otherAgent)]
        {
            world.report(key, program)
        }

        #expect(world.session(shell) == (isAsked ? engineRoot(inner) : nil))
        #expect(world.run.engine.memory.session(of: shell) == engineRoot(inner))
        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.otherAgent))
    }

    /// The memory has room for one, so it has let go of the shell by the time a walk from a tool goes past it. The
    /// shell's own answer still names the session it came into before the program above it began: that is final, and
    /// what comes through the shell goes with it.
    @Test func `one the memory let go of stands by its own answer when a walk goes past it`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 1
        var world = LateReadings(limits: limits)
        let outer = world.start(700, .otherAgent)
        let above = world.start(701, EngineProgram.shell.unread, under: outer)
        let shell = world.start(702, .shell, under: above)
        world.report(above, EngineProgram.agent.unread)
        let tool = world.start(703, .curl, under: shell)
        #expect(world.run.engine.memory.session(of: shell) == nil)
        #expect(world.answer(shell)?.awaitsSignature == false)

        world.report(above, .agent)

        #expect(world.session(above) == engineRoot(above))
        for key in [shell, tool] {
            #expect(world.session(key) == engineRoot(outer, EngineRegistry.otherAgent))
        }
    }

    /// An agent process was in the session of the same agent above it, and its tool with it. The program between those
    /// two turns out to be another agent, so the process has a session of its own from that moment on. The tool's
    /// signature is read in the same moment. The process is worked out again before the tool's turn, or the tool would
    /// stay in the session of the one between.
    @Test func `a tool read in the moment that gives its agent a session of its own is in that one`() {
        var world = LateReadings()
        let outer = world.start(700, .agent)
        let between = world.start(701, EngineProgram.otherAgent.unread, under: outer)
        let inner = world.start(702, .agent, under: between)
        let tool = world.start(703, EngineProgram.curl.unread, under: inner)
        #expect(world.session(inner) == engineRoot(outer))

        world.run.world.exec(between, .otherAgent)
        world.run.world.exec(tool, .curl)
        world.run.run()

        #expect(world.session(between) == engineRoot(between, EngineRegistry.otherAgent))
        for key in [inner, tool] {
            #expect(world.session(key) == engineRoot(inner))
        }
    }
}

// MARK: - From before the program began

extension SessionLateReadingPassedTests {
    @Test func `an agent from before the program above it began keeps a chain that is complete`() {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.shell.unread)
        let agent = world.start(701, .otherAgent, under: above)
        world.report(above, EngineProgram.agent.unread)

        world.report(above, .agent)

        #expect(world.session(above) == engineRoot(above))
        #expect(world.kept(agent, EngineRegistry.otherAgent)?.chain == SessionChain(
            sessions: [], leftOut: 0, isComplete: true
        ))
    }

    /// The resolver, asked now, would find the agent's session by the process responsible for the helper. When the
    /// helper was asked about, there was none.
    @Test func `one that rests on a responsible process from before the program began keeps its answer`() {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.shell.unread)
        let responsible = world.start(701, .shell, under: above)
        let helper = world.start(702, .curl, responsible: responsible)
        world.report(above, EngineProgram.agent.unread)
        #expect(world.answer(helper)?.awaitsSignature == false)

        world.report(above, .agent)

        #expect(world.session(above) == engineRoot(above))
        #expect(world.session(helper) == nil)
    }
}

// MARK: - After the memory dropped a process, or a change of registry file

extension SessionLateReadingPassedTests {
    /// The agent's process had a session with the program it ran before, which a memory with too little room dropped.
    /// Asked about again since, it and its tool are in none, and the tool's answer rests on the program still to be
    /// read, also once the tool has exited and its agent is asked about once more. So does the answer of what the tool
    /// started since: the moment the tool came into the session that was dropped says nothing of that.
    @Test func `one asked about after the memory dropped the session above it rests on the program there`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .otherAgent)
        world.report(agent, EngineProgram.agent.unread)
        let tool = world.start(701, .curl, under: agent)
        #expect(world.session(tool) == engineRoot(agent, EngineRegistry.otherAgent))
        _ = world.start(702, .bot)
        _ = world.start(703, .bot)
        world.changeFile(sequence: 2)
        #expect(world.session(agent) == nil)
        #expect(world.session(tool) == nil)
        let child = world.start(704, .curl, under: tool)
        world.exit(tool)
        world.changeFile(sequence: 3)

        world.report(agent, .agent)

        for key in [agent, tool, child] {
            #expect(world.session(key) == engineRoot(agent))
        }
    }

    /// The same, but the tool was started once the memory had dropped that session, so its walk went on past the
    /// agent's process and found none. That it was asked while the unread program ran still counts once the process
    /// above it is asked about again: it did not come through the session dropped there.
    @Test func `one that found none where the memory had dropped a session rests on the program there`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .otherAgent)
        world.report(agent, EngineProgram.agent.unread)
        _ = world.start(701, .bot)
        _ = world.start(702, .bot)
        let tool = world.start(703, .curl, under: agent)
        #expect(world.session(tool) == nil)
        world.exit(tool)
        world.changeFile(sequence: 2)
        #expect(world.session(agent) == nil)

        world.report(agent, .agent)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(tool) == engineRoot(agent))
    }

    /// A walk goes 32 links up. One cut short there that met nothing the memory keeps leaves nothing in it (§2, step
    /// 3), though it found an agent on its way. The tool at the end of this line is in the session of the agent below
    /// the program still to be read, and stays there: whether its agent is too far down for a walk to the top as well,
    /// or the memory has let go of all it knew of the line.
    @Test(arguments: [(agent: 36, capacity: 64), (agent: 10, capacity: 2)])
    func `one whose walk was cut short stays in the session it found`(agent: Int, capacity: Int) {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = capacity
        var world = LateReadings(limits: limits)
        let above = agent - 4
        var line: [ProcessKey] = []
        for place in 0 ..< 38 {
            let program = [above: EngineProgram.agent.unread, agent: .otherAgent][place] ?? .shell
            line.append(world.start(Int32(700 + place), program, under: line.last))
        }
        _ = world.start(800, .bot)
        _ = world.start(801, .bot)
        let tool = world.start(802, .curl, under: line.last)
        #expect(world.run.engine.memory.session(of: tool) == nil)
        #expect(world.session(tool) == engineRoot(line[agent], EngineRegistry.otherAgent))
        #expect(world.answer(tool)?.awaitsSignature == false)

        world.report(line[above], .agent)

        #expect(world.session(line[above]) == engineRoot(line[above]))
        for key in line[agent...] + [tool] {
            #expect(world.session(key) == engineRoot(line[agent], EngineRegistry.otherAgent))
        }
    }

    /// The tool's program is an agent, read only once the shell above it has gone on to another program, which is an
    /// agent too and is read last. The tool's session began with its program, before the shell's: nothing is missing in
    /// its chain. If it began after the shell's, that one is.
    @Test(arguments: [false, true])
    func `a session read late began with its program, not when it was read`(beganBelow: Bool) {
        var world = LateReadings()
        let shell = world.start(700, .shell)
        let tool = world.start(701, beganBelow ? .shell : EngineProgram.agent.unread, under: shell)
        world.report(shell, EngineProgram.otherAgent.unread)
        if beganBelow {
            world.report(tool, EngineProgram.agent.unread)
        }
        world.report(tool, .agent)
        #expect(world.kept(tool)?.chain == SessionChain(sessions: [], leftOut: 0, isComplete: true))

        world.report(shell, .otherAgent)

        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.otherAgent))
        #expect(world.kept(tool)?.chain == SessionChain(sessions: [], leftOut: 0, isComplete: !beganBelow))
        #expect(world.answer(tool)?.attribution.enclosing?.isComplete == !beganBelow)
    }

    /// The process above went on from its agent to a shell, and stays the root of its agent's session. That shell's
    /// signature shows no agent, so it finds nothing above the session that began below it meanwhile, though that one's
    /// process was there before the agent and so was never in the agent's session.
    @Test func `a program read that shows no agent puts no chain in doubt`() {
        var world = LateReadings()
        let above = world.start(700, .bot)
        let tool = world.start(701, .shell, under: above)
        world.report(above, .agent)
        world.report(above, EngineProgram.shell.unread)
        world.report(tool, .otherAgent)

        world.report(above, .shell)

        #expect(world.session(above) == engineRoot(above))
        #expect(world.kept(tool, EngineRegistry.otherAgent)?.chain == SessionChain(
            sessions: [engineRoot(above, EngineRegistry.bot)], leftOut: 0, isComplete: true
        ))
    }

    /// The file used before was applied to nothing above the tool, so it can have missed no session there (§2, "When
    /// the doubt of a change ends"): known from the start, the tool would be in no doubt. Below a shell that file was
    /// applied to, it would.
    @Test(arguments: [false, true])
    func `one worked out again is in a change's doubt only if something above it is older`(isOlder: Bool) {
        var world = LateReadings()
        var shell = world.start(700, .shell)
        world.changeFile(sequence: 2)
        if !isOlder {
            shell = world.start(701, .shell)
        }
        let agent = world.start(702, EngineProgram.agent.unread, under: shell)
        let tool = world.start(703, .curl, under: agent)
        let below = world.start(704, .curl, under: tool)

        world.report(agent, .agent)

        #expect(world.kept(agent)?.chain.isComplete == !isOlder)
        for key in [agent, tool, below] {
            #expect(world.session(key) == engineRoot(agent))
            #expect(world.answer(key)?.attribution.enclosing?.isComplete == !isOlder)
        }
    }
}

extension LateReadings {
    /// Has the engine read another registry file that knows the same agents, at a moment of its own.
    mutating func changeFile(sequence: Int, knowsOther: Bool = true) {
        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: sequence, other: knowsOther))
        run.engine.settle()
        run.world.tick()
    }
}
