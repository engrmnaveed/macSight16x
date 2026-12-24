// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// An answer is of the moment it was asked for, and what a program read late decides is what it would have been then
/// (actors-and-agents §4, "Members"): answers that came through a child from before the program began, that name a
/// session begun below it, or that rest on the process responsible.
@Suite("Session engine: an answer a late reading corrects is of the moment it was asked for")
struct SessionLateReadingAskedTests {
    /// A child from before the exec stays where it is. But what it starts since goes up past it, and the memory keeps
    /// for the child what that walk found, so what it starts later comes into the same session.
    @Test func `what an older child started since is in the agent's session, and what it starts later too`() {
        var world = LateReadings()
        let shell = world.start(700, .shell)
        let inner = world.start(701, .shell, under: shell)
        let old = world.start(702, .node, under: inner)
        world.report(shell, .otherAgent)
        world.report(inner, EngineProgram.agent.unread)
        let first = world.start(703, .curl, under: old)
        #expect(world.session(first) == engineRoot(shell, EngineRegistry.otherAgent))

        world.report(inner, .agent)
        let second = world.start(704, .curl, under: old)

        #expect(world.session(old) == nil)
        #expect(world.answer(old)?.awaitsSignature == false)
        #expect(world.session(first) == engineRoot(inner))
        #expect(world.session(second) == engineRoot(inner))
    }

    /// A tool came into the outer session through a shell that was there before the agent above it began to run. What
    /// becomes of the shell since says nothing of that: the tool's answer is final, and stays.
    @Test(arguments: [true, false])
    func `one that came through an older child stays, whatever became of that child`(exits: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let outer = world.start(700, .otherAgent)
        // It leaves its first program before that is read, so the shell's answer rests on it from the start.
        let above = world.start(701, EngineProgram.shell.unread, under: outer)
        let shell = world.start(702, .shell, under: above)
        world.report(above, EngineProgram.agent.unread)
        let tool = world.start(703, .curl, under: shell)
        if exits {
            let other = world.start(704, .curl)
            world.exit(shell)
            world.exit(other)
            #expect(world.run.engine.table.process(shell) == nil)
        } else {
            world.report(shell, .bot)
        }
        #expect(world.answer(tool)?.awaitsSignature == false)

        world.report(above, .agent)

        #expect(world.session(above) == engineRoot(above))
        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.otherAgent))
    }

    /// An agent below programs still to be read is in a session of its own, and its tool in that one. What becomes of
    /// the process above it says nothing of either, so what was final stays final.
    @Test(arguments: [true, false])
    func `one in a session begun below stays final, whatever becomes of what is above`(rootIsLetGo: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let outer = world.start(700, EngineProgram.shell.unread)
        let above = world.start(701, EngineProgram.shell.unread, under: outer)
        let agent = world.start(702, .otherAgent, under: above)
        let tool = world.start(703, .curl, under: agent)
        let isLetGo = rootIsLetGo ? agent : nil
        if let isLetGo {
            world.exit(isLetGo)
            _ = world.start(704, .curl)
            world.exit(world.start(705, .curl))
        }
        #expect((world.run.engine.table.process(agent) == nil) == rootIsLetGo)
        #expect(world.answer(tool)?.awaitsSignature == false)

        // The one above comes into the outer session with the first, and runs a bot in place of its program next.
        world.report(outer, .agent)
        world.report(above, .bot)

        for key in [agent, tool] where key != isLetGo {
            #expect(world.answer(key)?.awaitsSignature == false)
            #expect(world.session(key) == engineRoot(agent, EngineRegistry.otherAgent))
        }
    }

    /// The table let go of a process between a shell and the program above it. What the shell starts now is told what
    /// the shell was last told: nothing, but that the program was still to be read. If the program began after that, no
    /// walk from here ever went up to it.
    @Test(arguments: [true, false])
    func `one below a process whose way up is gone goes where that one was`(ranThen: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let above = world.start(700, ranThen ? EngineProgram.agent.unread : EngineProgram.shell.unread)
        let between = world.start(701, .shell, under: above)
        let shell = world.start(702, .shell, under: between)
        if !ranThen {
            world.report(above, EngineProgram.agent.unread)
        }
        world.exit(between)
        world.exit(world.start(703, .curl))
        #expect(world.run.engine.table.process(between) == nil)
        let tool = world.start(704, .curl, under: shell)
        #expect(world.answer(tool)?.awaitsSignature == ranThen)

        world.report(above, .agent)

        for key in [shell, tool] {
            #expect(world.session(key) == (ranThen ? engineRoot(above) : nil))
        }
    }

    /// A shell is asked about before a program between it and an outer agent becomes an agent, and again after, with
    /// neither read yet. It came into the outer session the first time, and so did the tool it started, though the walk
    /// from the tool found nothing on the shell then. Whichever is read first.
    @Test(arguments: [true, false])
    func `one asked about before and after a program above it began is where it was first`(outerFirst: Bool) {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.otherAgent.unread)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(inner, EngineProgram.agent.unread)
        world.report(shell, .node)
        let tool = world.start(703, .curl, under: shell)

        if outerFirst {
            world.report(outer, .otherAgent)
        }
        world.report(inner, .agent)
        if !outerFirst {
            #expect(world.session(shell) == engineRoot(inner))
            #expect(world.answer(shell)?.awaitsSignature == true)
            world.report(outer, .otherAgent)
        }

        #expect(world.session(inner) == engineRoot(inner))
        for key in [shell, tool] {
            #expect(world.session(key) == engineRoot(outer, EngineRegistry.otherAgent))
        }
        #expect(world.kept(inner)?.counts.joined == 0)
    }

    /// The shell was there before the agent, and nothing is asked about it after. The walk from an agent it starts goes
    /// past it, and would have found the session.
    @Test func `one that only a walk went past keeps its answer, and what it starts later is in the session`() {
        var world = LateReadings()
        let agent = world.start(700, .shell)
        let shell = world.start(701, .shell, under: agent)
        world.report(agent, EngineProgram.agent.unread)
        let nested = world.start(702, .otherAgent, under: shell)
        #expect(world.answer(shell)?.awaitsSignature == false)

        world.report(agent, .agent)
        #expect(world.session(shell) == nil)
        #expect(world.session(nested) == engineRoot(nested, EngineRegistry.otherAgent))

        world.report(agent, .bot)
        let tool = world.start(703, .curl, under: shell)
        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.session(shell) == nil)
    }

    /// A walk went past a shell from before the agent, and would have brought it into the agent's session. One between
    /// has begun a session of its own since, and only then did the memory come to keep one for the shell.
    @Test func `one that a walk went past stays in that session, whatever began between them since`() {
        var world = LateReadings()
        let agent = world.start(700, .shell)
        let between = world.start(701, .shell, under: agent)
        let shell = world.start(702, .shell, under: between)
        world.report(agent, EngineProgram.agent.unread)
        let first = world.start(703, .curl, under: shell)
        world.report(between, .otherAgent)
        let second = world.start(704, .curl, under: shell)
        #expect(world.session(second) == engineRoot(between, EngineRegistry.otherAgent))

        world.report(agent, .agent)

        for key in [first, second] {
            #expect(world.session(key) == engineRoot(agent))
        }
        #expect(world.session(shell) == nil)
        #expect(world.session(between) == engineRoot(between, EngineRegistry.otherAgent))
    }

    /// Two between an agent and a tool began sessions of their own, one after the other, long after the tool was
    /// started: it came into neither.
    @Test func `one from before the agents between is in the session of the one above them`() {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let agent = world.start(701, EngineProgram.agent.unread, under: outer)
        let upper = world.start(702, .shell, under: agent)
        let lower = world.start(703, .shell, under: upper)
        let tool = world.start(704, .curl, under: lower)
        world.report(upper, .pathAgent)
        world.report(lower, .bot)
        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.otherAgent))

        world.report(agent, .agent)

        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.session(upper) == engineRoot(upper, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(world.session(lower) == engineRoot(lower, EngineRegistry.bot))
    }

    /// A shell in a session came to run that session's agent, which begins no session there. A program between the two
    /// turns out to run another agent, so the shell did begin one, with that `exec`: what it had started before is in
    /// the one the program began.
    @Test func `one from before a process between came to run the outer agent is in the session of the one read`() {
        var world = LateReadings()
        let outer = world.start(700, .agent)
        let above = world.start(701, EngineProgram.otherAgent.unread, under: outer)
        let shell = world.start(702, .shell, under: above)
        let before = world.start(703, .curl, under: shell)
        world.report(shell, .agent)
        let after = world.start(704, .curl, under: shell)
        #expect([shell, before, after].allSatisfy { world.session($0) == engineRoot(outer) })

        world.report(above, .otherAgent)

        #expect(world.session(before) == engineRoot(above, EngineRegistry.otherAgent))
        #expect(world.session(shell) == engineRoot(shell))
        #expect(world.session(after) == engineRoot(shell))
        #expect(world.kept(shell)?.chain.sessions.contains(engineRoot(above, EngineRegistry.otherAgent)) == true)
    }

    /// An agent process joined a session of its own agent whose root ran another by then, not read yet. Known at once,
    /// it would have begun a session, and what it started would have been in that one: also below a process that has
    /// gone on to a session of its own since.
    @Test func `one below an agent that turns out to have begun a session is in that one`() {
        var world = LateReadings()
        let outer = world.start(700, .pathAgent)
        world.report(outer, EngineProgram.bot.unread)
        let nested = world.start(701, .pathAgent, under: outer)
        let shell = world.start(702, .shell, under: nested)
        let tool = world.start(703, .curl, under: shell)
        world.report(shell, .otherAgent)
        #expect(world.session(tool) == engineRoot(outer, EngineRegistry.pathAgent, rule: .executablePath))

        world.report(outer, .bot)

        for key in [nested, tool] {
            #expect(world.session(key) == engineRoot(nested, EngineRegistry.pathAgent, rule: .executablePath))
        }
        #expect(world.session(shell) == engineRoot(shell, EngineRegistry.otherAgent))
    }

    /// A shell from before the inner agent began would have been in the outer one's session, and with it all that came
    /// into the inner session through it. One between has begun a session of its own since, which changes nothing for
    /// what it had started before.
    @Test func `one that came into an inner session through an older one goes with that one`() {
        var world = LateReadings()
        let outer = world.start(700, EngineProgram.agent.unread)
        let inner = world.start(701, .shell, under: outer)
        let old = world.start(702, .shell, under: inner)
        world.report(inner, .otherAgent)
        world.report(old, .node)
        let between = world.start(703, .shell, under: old)
        let tool = world.start(704, .curl, under: between)
        world.report(between, .bot)
        for key in [old, tool] {
            #expect(world.session(key) == engineRoot(inner, EngineRegistry.otherAgent))
            #expect(world.answer(key)?.awaitsSignature == true)
        }

        world.report(outer, .agent)

        for key in [old, tool] {
            #expect(world.session(key) == engineRoot(outer))
        }
        #expect(world.session(inner) == engineRoot(inner, EngineRegistry.otherAgent))
        #expect(world.session(between) == engineRoot(between, EngineRegistry.bot))
    }
}

// MARK: - By the process responsible

extension SessionLateReadingAskedTests {
    /// The session a helper was found in by the process responsible for it, which the table let go of since, still
    /// lacks the signature of its program. That comes to the helper's answer too, unless the root runs another by then.
    @Test(arguments: [true, false])
    func `one whose session's program is still to be read is not final`(isRead: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let root = world.start(700, EngineProgram.pathAgent.unread)
        let shell = world.start(701, .shell, under: root)
        let helper = world.start(702, .curl, responsible: shell)
        world.exit(shell)
        world.exit(world.start(703, .curl))
        #expect(world.run.engine.table.process(shell) == nil)
        #expect(world.session(helper) == engineRoot(root, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(world.answer(helper)?.awaitsSignature == true)

        world.report(root, isRead ? .pathAgent : EngineProgram.shell.unread)

        #expect(world.answer(helper)?.rootProgram?.signing.isKnown == isRead)
        #expect(world.answer(helper)?.awaitsSignature == false)
    }

    @Test func `one that rests on the process responsible is worked out again with it`() {
        var world = LateReadings()
        let agent = world.start(700, EngineProgram.agent.unread)
        let helper = world.start(701, .curl, responsible: agent)
        #expect(world.session(helper) == nil)
        #expect(world.answer(helper)?.awaitsSignature == true)

        world.report(agent, .agent)

        #expect(world.session(helper) == engineRoot(agent))
        #expect(world.answer(helper)?.attribution.link == .responsibleProcess(agent))
    }

    @Test func `one that rested on a responsible process the table let go of keeps its answer`() {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let above = world.start(700, EngineProgram.otherAgent.unread)
        let agent = world.start(701, .agent, under: above)
        let helper = world.start(702, .curl, responsible: agent)
        let other = world.start(703, .curl)
        world.exit(agent)
        world.exit(other)
        #expect(world.run.engine.table.process(agent) == nil)
        #expect(world.session(helper) == engineRoot(agent))

        world.report(above, .otherAgent)

        #expect(world.session(helper) == engineRoot(agent))
    }

    /// The process responsible is the root of a session, and a program above that one is still to be read. Whatever it
    /// is, the helper stays in that session.
    @Test func `one that rests on a responsible process in a session of its own is final`() {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.otherAgent.unread)
        let agent = world.start(701, .agent, under: above)
        let helper = world.start(702, .curl, responsible: agent)
        #expect(world.session(helper) == engineRoot(agent))
        #expect(world.answer(helper)?.awaitsSignature == false)

        world.report(above, .otherAgent)

        #expect(world.session(helper) == engineRoot(agent))
        // Nor is it worked out again: a memory that let go of the session could say something else now.
        #expect(!world.run.engine.answeredAgain.contains(helper))
    }

    /// The process responsible for a helper runs another agent by the time the one above it is read. The resolver,
    /// asked now, would name that agent's session, which began after the helper was asked about.
    @Test func `one that rested on a responsible process now in another session keeps its answer`() {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.agent.unread)
        let responsible = world.start(701, .shell, under: above)
        let helper = world.start(702, .curl, responsible: responsible)
        world.report(responsible, .otherAgent)

        world.report(above, .agent)

        #expect(world.session(responsible) == engineRoot(responsible, EngineRegistry.otherAgent))
        #expect(world.session(helper) == nil)
        #expect(world.answer(helper)?.awaitsSignature == false)
    }

    /// The same moment that reads the one above the process responsible has the helper's own parent run an agent, which
    /// the helper was there before.
    @Test func `one that rested on a responsible process is not taken into a session its parent begins just then`() {
        var world = LateReadings()
        let above = world.start(700, EngineProgram.otherAgent.unread)
        let responsible = world.start(701, .shell, under: above)
        let parent = world.start(702, .shell)
        let helper = world.start(703, .curl, under: parent, responsible: responsible)

        world.run.world.exec(above, .otherAgent)
        world.run.world.exec(parent, .agent)
        world.run.run()

        #expect(world.session(parent) == engineRoot(parent))
        #expect(world.session(responsible) == engineRoot(above, EngineRegistry.otherAgent))
        #expect(world.session(helper) != engineRoot(parent))
    }
}
