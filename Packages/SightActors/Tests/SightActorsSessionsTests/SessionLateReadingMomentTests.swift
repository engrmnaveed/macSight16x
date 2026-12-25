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

    /// The same where the moment of the reading also has news of the inner process itself, which says nothing of when
    /// that came into the other session.
    @Test(arguments: [true, false])
    func `so it is if the moment of the reading has news of that process too`(isLate: Bool) {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let between = world.start(701, isLate ? EngineProgram.agent.unread : .agent, under: outer)
        let shell = world.start(702, .shell, under: between)
        let inner = world.start(703, .otherAgent, under: shell)
        world.report(shell, isLate ? EngineProgram.bot.unread : .bot)
        world.run.world.exec(between, .agent)
        world.run.world.chdir(inner, "/Users/example/dev/elsewhere")
        world.run.run()
        world.report(shell, .bot)

        #expect(world.session(inner) == engineRoot(inner, EngineRegistry.otherAgent))
        #expect(world.answer(inner)?.attribution.enclosing?.isComplete == true)
        #expect(world.kept(inner, EngineRegistry.otherAgent)?.chain.isComplete == true)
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

    /// The fourth stated limit of the correction (actors-and-agents §4). A shell was asked about before either program
    /// above it began, and since then only walks from below went past it, of which the latest alone is noted: after the
    /// inner program began. So the session the memory keeps for it is the inner one's, and what it starts from then on
    /// is named in that one, by an answer that says it is final.
    @Test(arguments: [true, false])
    func `a limit, of the walks that went past a process only the latest is noted`(isLate: Bool) {
        var world = LateReadings()
        let outer = world.start(700, .shell)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(outer, isLate ? EngineProgram.agent.unread : .agent)
        let first = world.start(703, .curl, under: shell)
        world.report(inner, isLate ? EngineProgram.bot.unread : .bot)
        let second = world.start(704, .curl, under: shell)
        world.report(outer, .agent)
        world.report(inner, .bot)

        let third = world.start(705, .curl, under: shell)

        #expect(world.session(shell) == nil)
        #expect(world.session(first) == engineRoot(outer))
        for tool in [second, third] {
            #expect(world.answer(tool)?.awaitsSignature == false)
            withKnownIssue("Of the walks that went past a process, only the latest is noted.") {
                #expect(world.session(tool) == engineRoot(outer))
            } when: {
                isLate
            }
        }
    }

    /// The same limit where the table has let go of a process between the tool and the shell before the outer program
    /// is read: nothing leads from the tool to the shell, which was in the outer session before the inner one began.
    @Test(arguments: [true, false])
    func `a limit, the way up is lost once the table lets go of a process on it`(isLate: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let outer = world.start(700, isLate ? EngineProgram.agent.unread : .agent)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(inner, isLate ? EngineProgram.bot.unread : .bot)
        let between = world.start(703, .shell, under: shell)
        let tool = world.start(704, .curl, under: between)
        world.exit(between)
        world.exit(world.start(705, .curl))
        #expect(world.run.engine.table.process(between) == nil)

        world.report(outer, .agent)
        world.report(inner, .bot)

        #expect(world.session(shell) == engineRoot(outer))
        #expect(world.answer(tool)?.awaitsSignature == false)
        withKnownIssue("Nothing leads up past a process that the table has let go of.") {
            #expect(world.session(tool) == engineRoot(outer))
        } when: {
            isLate
        }
    }

    /// The same limit where the shell runs an agent in its place by then: what was noted of it before is let go of. So
    /// nothing tells that the shell was in the outer session before the inner program began, and what it started after
    /// that is named in the inner one.
    @Test(arguments: [true, false])
    func `a limit, what was noted of a process is let go of once it begins a session`(isLate: Bool) {
        var world = LateReadings()
        let outer = world.start(700, isLate ? EngineProgram.agent.unread : .agent)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(inner, isLate ? EngineProgram.bot.unread : .bot)
        let tool = world.start(703, .curl, under: shell)
        world.report(shell, .otherAgent)

        world.report(inner, .bot)
        world.report(outer, .agent)

        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.otherAgent))
        #expect(world.answer(tool)?.awaitsSignature == false)
        withKnownIssue("What was noted of a process is let go of once it begins a session of its own.") {
            #expect(world.session(tool) == engineRoot(outer))
        } when: {
            isLate
        }
    }

    /// The last stated limit. Two processes of an agent that only a new file knows had exited, one started by the
    /// other. What a walk brings in through the lower one since is in the session that walk gave the upper one, and
    /// goes with the lower one when the program above is read.
    @Test(arguments: [true, false])
    func `a limit, what came in through the lower of two exited agents goes with it`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.bot.unread : .bot)
        let upper = world.start(701, .otherAgent, under: outer)
        let lower = world.start(702, .otherAgent, under: upper)
        world.exit(lower)
        world.exit(upper)
        world.changeFile(sequence: 3)
        let tool = world.start(703, .curl, under: lower)
        #expect(world.session(tool)?.agent == EngineRegistry.otherAgent)

        world.report(outer, .bot)

        #expect(world.session(lower) == engineRoot(outer, EngineRegistry.bot))
        #expect(world.answer(tool)?.awaitsSignature == false)
        withKnownIssue("What came in through the lower of two exited agents goes with it.") {
            #expect(world.session(tool)?.agent == EngineRegistry.otherAgent)
        } when: {
            isLate
        }
    }
}
