// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Of which moment an answer is that was worked out again: of the one it was first asked in, never of the reading that
/// corrected it. So a program that began between the two did not run by then (actors-and-agents §4, "What stays where
/// it is"). Each is asked too with every signature known at once.
@Suite("Session engine: of which moment a corrected answer is")
struct SessionLateReadingMomentTests {
    /// A helper is in the session that the process responsible for it was in when it was asked about. That one has run
    /// another agent in its place since, which is read after the first.
    @Test(arguments: [true, false])
    func `one that rests on a responsible process is of the moment it was asked about`(isLate: Bool) {
        var world = LateReadings()
        let agent = world.start(700, isLate ? EngineProgram.otherAgent.unread : .otherAgent)
        let shell = world.start(701, .shell, under: agent)
        let helper = world.start(702, .curl, responsible: shell)
        world.report(shell, isLate ? EngineProgram.bot.unread : .bot)

        world.report(agent, .otherAgent)
        #expect(world.session(helper) == engineRoot(agent, EngineRegistry.otherAgent))
        #expect(world.answer(helper)?.awaitsSignature == false)
        world.report(shell, .bot)

        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.bot))
        #expect(world.session(helper) == engineRoot(agent, EngineRegistry.otherAgent))
    }

    /// The parent of a helper was asked about before the program above it began, and not since: that the helper is
    /// worked out again by the process responsible asks nothing about it. So once the table has let go of the process
    /// above, nothing leads to that one's session.
    @Test(arguments: [true, false])
    func `a parent is not asked about when a helper is worked out again`(isLate: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let above = world.start(699, .shell)
        let agent = world.start(700, isLate ? EngineProgram.otherAgent.unread : .otherAgent)
        let shell = world.start(701, .shell, under: above)
        let helper = world.start(702, .curl, under: shell, responsible: agent)
        world.report(above, isLate ? EngineProgram.bot.unread : .bot)
        world.report(agent, .otherAgent)
        #expect(world.session(helper) == engineRoot(agent, EngineRegistry.otherAgent))
        world.report(above, .bot)
        world.exit(above)
        world.exit(world.start(703, .curl))
        #expect(world.run.engine.table.process(above) == nil)

        let child = world.start(704, .curl, under: shell)

        #expect(world.session(child) == nil)
        #expect(world.session(helper) == engineRoot(agent, EngineRegistry.otherAgent))
    }

    /// An agent process joined the outer session of its agent, and is found to have been below another agent, so it
    /// began a session of its own in that one. The shell above it ran an agent in its place only after that: the chain
    /// lacks no session, and says that it is complete.
    @Test(arguments: [true, false])
    func `a session that a correction began is of the moment its process came into the other one`(isLate: Bool) {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let between = world.start(701, isLate ? EngineProgram.agent.unread : .agent, under: outer)
        let shell = world.start(702, .shell, under: between)
        let inner = world.start(703, .otherAgent, under: shell)
        world.report(shell, isLate ? EngineProgram.bot.unread : .bot)
        world.report(between, .agent)
        world.report(shell, .bot)

        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.bot))
        #expect(world.session(inner) == engineRoot(inner, EngineRegistry.otherAgent))
        let chain = SessionChain(
            sessions: [engineRoot(outer, EngineRegistry.otherAgent), engineRoot(between)], leftOut: 0, isComplete: true
        )
        #expect(world.answer(inner)?.attribution.enclosing == chain)
        #expect(world.kept(inner, EngineRegistry.otherAgent)?.chain == chain)
    }

    /// The same where the shell ran the agent before the inner one was started: that session is lacking, so the chain
    /// says that it may be incomplete.
    @Test func `a session that a correction began under two programs lacks the later one`() {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let between = world.start(701, EngineProgram.agent.unread, under: outer)
        let shell = world.start(702, .shell, under: between)
        world.report(shell, EngineProgram.bot.unread)
        let inner = world.start(703, .otherAgent, under: shell)
        world.report(between, .agent)
        world.report(shell, .bot)

        #expect(world.session(inner) == engineRoot(inner, EngineRegistry.otherAgent))
        #expect(world.answer(inner)?.attribution.enclosing?.isComplete == false)
        #expect(world.kept(inner, EngineRegistry.otherAgent)?.chain.isComplete == false)
    }
}
