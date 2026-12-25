// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a process is in without the program read late stays as it is with the program known from the start
/// (actors-and-agents §4, "Members"). Each is run both ways.
@Suite("Session engine: what a late reading leaves alone")
struct SessionLateReadingStaysTests {
    /// The process between runs the outer agent too and is in its session, read or not, and so is the tool. That one
    /// had exited when a new file came to know its program, and the child's walk since gave it a session of its own in
    /// the memory. The reading finds nothing for it that its answer does not say.
    @Test(arguments: [true, false])
    func `one in the session found keeps what a new file made of it`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, .agent)
        let between = world.start(701, isLate ? EngineProgram.agent.unread : .agent, under: outer)
        let tool = world.start(702, .otherAgent, under: between)
        let child = world.start(703, .curl, under: tool)
        world.exit(tool)
        world.changeFile(sequence: 3)

        world.report(between, .agent)

        for key in [between, tool, child] {
            #expect(world.session(key) == engineRoot(outer))
        }
        #expect(world.run.engine.memory.session(of: tool) == engineRoot(tool, EngineRegistry.otherAgent))
    }

    /// Two processes run an agent that only a new file knows, one started by the other. A walk went past both while the
    /// program above them ran, and before the new file. So by then each was in that program's session, and each begins
    /// one of its own in it when its agent is known: the lower one too, whose answer named the upper one's until the
    /// program above was read.
    ///
    /// The tool was there before the new file, so it stays in the outer session. Only if the lower agent was still to
    /// be read when the file came is it in that one's: a program read late counts from when it began to run.
    @Test(arguments: [true, false], [true, false])
    func `an agent that a new file made known began its session with that file`(isOuterLate: Bool, isLowerLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, .shell)
        let upper = world.start(701, .otherAgent, under: outer)
        let lower = world.start(702, isLowerLate ? EngineProgram.otherAgent.unread : .otherAgent, under: upper)
        world.report(outer, isOuterLate ? EngineProgram.bot.unread : .bot)
        let tool = world.start(703, .curl, under: lower)
        world.changeFile(sequence: 3)
        world.report(lower, .otherAgent)

        world.report(outer, .bot)

        let own = engineRoot(lower, EngineRegistry.otherAgent)
        #expect(world.session(upper) == engineRoot(upper, EngineRegistry.otherAgent))
        #expect(world.session(lower) == own)
        #expect(world.session(tool) == (isLowerLate ? own : engineRoot(outer, EngineRegistry.bot)))
    }

    /// The tool had exited when a new file came to know its program, so nobody saw it begin a session: it is in the one
    /// of the program read, as under the file used while it ran.
    @Test(arguments: [true, false])
    func `one that had exited before a new file knew its agent begins no session`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let agent = world.start(700, isLate ? EngineProgram.agent.unread : .agent)
        let tool = world.start(701, .otherAgent, under: agent)
        let child = world.start(702, .curl, under: tool)
        world.exit(tool)
        world.changeFile(sequence: 3)

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.session(child) == engineRoot(agent))
    }

    /// What a walk brings into the session of the one that had exited since the file is in that one. The program above
    /// began while the tool was running, and one further up began before both.
    @Test(arguments: [true, false], [[699, 700], [700, 699]] as [[Int32]])
    func `one that a new file brought into the session of an exited agent stays there`(isLate: Bool, order: [Int32]) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(699, isLate ? EngineProgram.bot.unread : .bot)
        let agent = world.start(700, .shell, under: outer)
        let tool = world.start(701, .otherAgent, under: agent)
        let before = world.start(702, .curl, under: tool)
        world.report(agent, isLate ? EngineProgram.agent.unread : .agent)
        world.exit(tool)
        world.changeFile(sequence: 3)
        let after = world.start(703, .curl, under: tool)
        #expect(world.session(after) == engineRoot(tool, EngineRegistry.otherAgent))

        for pid in order {
            world.report(pid == 699 ? outer : agent, pid == 699 ? .bot : .agent)
        }

        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.bot))
        #expect(world.session(before) == engineRoot(outer, EngineRegistry.bot))
        #expect(world.session(after) == engineRoot(tool, EngineRegistry.otherAgent))
        // Read late, the outer session is not in its chain, which a change of file leaves in doubt as it is.
        let chain = world.answer(after)?.attribution.enclosing
        #expect(chain?.sessions == (isLate ? [] : [engineRoot(outer, EngineRegistry.bot)]))
        #expect(chain?.isComplete == false)
    }

    /// The agent above began while the tool was running, so what the tool started before it is asked about again under
    /// the new file: in the session of the tool then, though that one had exited.
    @Test(arguments: [true, false])
    func `one from before the agent began is in the exited one's session since a new file knew it`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let agent = world.start(700, .shell)
        let tool = world.start(701, .otherAgent, under: agent)
        let child = world.start(702, .curl, under: tool)
        world.report(agent, isLate ? EngineProgram.agent.unread : .agent)
        world.exit(tool)
        world.changeFile(sequence: 3)

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.session(child) == engineRoot(tool, EngineRegistry.otherAgent))
    }

    /// The same once the table, at its limit of exited records, has let go of the one that had exited, before the
    /// program above it is read or in that very moment. What rested on that one rests on the program above it from then
    /// on, but did not come into its session through that program.
    @Test(arguments: [false, true])
    func `one in the session of an exited agent stays there once the table lets go of that agent`(isRightThen: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, EngineProgram.agent.unread)
        let tool = world.start(701, .otherAgent, under: outer)
        world.exit(tool)
        world.changeFile(sequence: 3)
        let child = world.start(702, .curl, under: tool)
        let last = world.start(703, .curl)
        if isRightThen {
            world.run.world.exit(last)
            world.run.world.exec(outer, .agent)
            world.run.run()
        } else {
            world.exit(last)
            #expect(world.run.engine.table.process(tool) == nil)
            world.report(outer, .agent)
        }

        #expect(world.run.engine.table.process(tool) == nil)
        #expect(world.session(child) == engineRoot(tool, EngineRegistry.otherAgent))
    }

    /// The same once another file, in use when the program above is read, does not know the agent any more.
    @Test func `one in the session of an exited agent stays there under a file that does not know that agent`() {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, EngineProgram.agent.unread)
        let tool = world.start(701, .otherAgent, under: outer)
        world.exit(tool)
        world.changeFile(sequence: 3)
        let child = world.start(702, .curl, under: tool)
        world.changeFile(sequence: 4, knowsOther: false)

        world.report(outer, .agent)

        #expect(world.session(tool) == engineRoot(outer))
        #expect(world.session(child) == engineRoot(tool, EngineRegistry.otherAgent))
    }

    /// An agent that had exited before a new file knew it is found to have been in the session of one of its own kind.
    /// It still began none itself, so it is in the session of an agent between the two that is read after that.
    @Test(arguments: [true, false])
    func `one that had exited begins no session either once it was in one of its own agent`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.otherAgent.unread : .otherAgent)
        let between = world.start(701, isLate ? EngineProgram.bot.unread : .bot, under: outer)
        let tool = world.start(702, .otherAgent, under: between)
        world.exit(tool)
        world.changeFile(sequence: 3)
        world.report(outer, .otherAgent)

        world.report(between, .bot)

        #expect(world.session(tool) == engineRoot(between, EngineRegistry.bot))
        #expect(world.kept(tool, EngineRegistry.otherAgent) == nil)
    }

    /// The process responsible is from before the program above it began, so that program never decided the answer. Nor
    /// does it once the process begins a session of its own.
    @Test func `one that rests on a responsible process is final still once that one begins a session`() {
        var world = LateReadings()
        let outer = world.start(700, .agent)
        let shell = world.start(701, EngineProgram.shell.unread, under: outer)
        let app = world.start(702, .node, under: shell)
        world.report(shell, EngineProgram.otherAgent.unread)
        let tool = world.start(703, .curl, responsible: app)
        #expect(world.answer(tool)?.awaitsSignature == false)

        world.report(app, .bot)
        #expect(world.answer(tool)?.awaitsSignature == false)
        world.report(shell, .otherAgent)

        #expect(world.session(tool) == engineRoot(outer))
    }

    /// An agent that had exited before a new file knew it, and for which the one read is responsible. Its child's walk
    /// gave it a session of its own in the memory since, which it would meet first. So it stays as it was, a limit that
    /// §4 states.
    @Test func `one that rests on a responsible process stays once a new file gave it a session of its own`() {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let agent = world.start(700, EngineProgram.agent.unread)
        let tool = world.start(701, .otherAgent, responsible: agent)
        _ = world.start(702, .curl, under: tool)
        let other = world.start(703, .otherAgent, responsible: agent)
        world.exit(tool)
        world.exit(other)
        world.changeFile(sequence: 3)

        world.report(agent, .agent)

        #expect(world.session(tool) == nil)
        #expect(world.session(other) == engineRoot(agent))
    }

    /// The inner agent's session began before the program above it did, and goes on while its process runs another
    /// program. That the process came to run the agent again, below the program read late, begins no other session. So
    /// its chain lacks none.
    @Test(arguments: [true, false])
    func `a session that its root came back to keeps its chain`(isLate: Bool) {
        var world = LateReadings()
        let above = world.start(700, .shell)
        let inner = world.start(701, .agent, under: above)
        world.report(above, isLate ? EngineProgram.otherAgent.unread : .otherAgent)
        world.report(inner, .node)
        world.report(inner, isLate ? EngineProgram.agent.unread : .agent)
        world.report(inner, .agent)
        world.report(above, .otherAgent)

        #expect(world.session(above) == engineRoot(above, EngineRegistry.otherAgent))
        #expect(world.session(inner) == engineRoot(inner))
        #expect(world.answer(inner)?.attribution.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: true))
    }
}
