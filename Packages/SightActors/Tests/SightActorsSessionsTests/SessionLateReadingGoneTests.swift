// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a program read late decides does not depend on whether the table still holds the processes between, or the
/// engine the sessions that ended (actors-and-agents §4, "Members"). It can depend on what a memory with too little
/// room has dropped, but not in everything.
@Suite("Session engine: a late reading, and what the table, the engine or the memory has let go of")
struct SessionLateReadingGoneTests {
    /// Seeds 1380493 and 1380579. The memory dropped the agent and shell, so a walk from the second tool
    /// finds neither in a session. Giving the shell another turn must not pass that walk's moment to the first
    /// tool, which was last asked about before the bot began.
    @Test(arguments: [false, true])
    func `a walk from a later tool does not move an earlier one to a program that began between them`(exits: Bool) {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 1
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .agent)
        let shell = world.start(701, EngineProgram.shell.unread, under: agent)
        let early = world.start(702, .curl, under: shell)
        world.report(agent, EngineProgram.bot.unread)
        world.report(shell, .shell)
        let late = world.start(703, .curl, under: shell)
        if exits {
            world.exit(shell)
        } else {
            world.report(shell, .node)
        }
        #expect(world.answer(early)?.awaitsSignature == false)

        world.report(agent, .bot)

        #expect(world.session(early) == engineRoot(agent))
        #expect(world.session(late) == engineRoot(agent, EngineRegistry.bot))
    }
}

extension SessionLateReadingGoneTests {
    /// The table lets go of the shell in the very moment that reports its tool, as when a provider held the tool back.
    /// The memory still answers for the shell then, and what the shell's answer rests on the tool's rests on too.
    @Test(arguments: [false, true])
    func `one reported as the table lets go of its parent rests on the program above that one`(hasOuter: Bool) {
        var limits = SessionEngineLimits()
        limits.keptAfterExit = .seconds(5)
        var world = LateReadings(limits: limits)
        let outer = world.start(700, hasOuter ? .otherAgent : .shell)
        let agent = world.start(701, EngineProgram.agent.unread, under: outer)
        let shell = world.start(702, .shell, under: agent)
        world.exit(shell)
        world.run.world.tick(10)
        let tool = world.start(703, .curl, under: shell)
        #expect(world.run.engine.table.process(shell) == nil)
        #expect(world.session(tool) == (hasOuter ? engineRoot(outer, EngineRegistry.otherAgent) : nil))
        #expect(world.answer(tool)?.awaitsSignature == true)

        world.report(agent, .agent)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(tool) == engineRoot(agent))
    }

    /// The same, and the program above the shell is read in that very moment too: the shell is found to have been in
    /// the agent's session before the tool's turn comes, though the table has let go of the shell already.
    @Test func `one reported as the table lets go of its parent and the agent is read is in the agent's session`() {
        var limits = SessionEngineLimits()
        limits.keptAfterExit = .seconds(5)
        var world = LateReadings(limits: limits)
        let outer = world.start(700, .otherAgent)
        let agent = world.start(701, EngineProgram.agent.unread, under: outer)
        let shell = world.start(702, .shell, under: agent)
        world.exit(shell)
        world.run.world.tick(10)
        world.run.world.exec(agent, .agent)
        let tool = world.start(703, .curl, under: shell)
        #expect(world.run.engine.table.process(shell) == nil)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(tool) == engineRoot(agent))
        #expect(world.kept(agent)?.counts.joined == 1)
    }

    /// The tool is from before the program above it, and a walk from what it started went past it while that one ran:
    /// with the program known, the memory would have had the tool in its session from then on. So it is there when it
    /// is asked about itself, though the shell between is gone by then and nothing leads up from it any more.
    @Test func `one asked about after its parent is gone is where the latest walk past it would have found it`() {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .shell)
        let shell = world.start(701, .shell, under: agent)
        let tool = world.start(702, .shell, under: shell)
        world.report(agent, EngineProgram.agent.unread)
        let first = world.start(703, .curl, under: tool)
        #expect(world.answer(tool)?.awaitsSignature == false)
        world.exit(shell)
        world.exit(world.start(704, .curl))
        #expect(world.run.engine.table.process(shell) == nil)

        world.report(tool, .node)
        #expect(world.session(tool) == nil)
        #expect(world.answer(tool)?.awaitsSignature == true)
        world.report(agent, .agent)

        #expect(world.session(agent) == engineRoot(agent))
        for key in [tool, first] {
            #expect(world.session(key) == engineRoot(agent))
            #expect(world.answer(key)?.awaitsSignature == false)
        }
    }

    /// The bot had a session of its own, which the memory dropped, and the table let go of the shell above it. When it
    /// goes on to a program that is no agent, nothing tells of the session any more, nor of what is above it. That it
    /// was in a session does not mean it was in the one above, and what it starts since has nothing above it either.
    @Test func `one whose own session is lost with the way up is in no session above`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .shell)
        world.report(agent, EngineProgram.agent.unread)
        let shell = world.start(701, .shell, under: agent)
        let bot = world.start(702, .bot, under: shell)
        world.exit(shell)
        world.exit(world.start(703, .curl))
        for pid in 704 ... 706 as ClosedRange<Int32> {
            _ = world.start(pid, .bot)
        }
        #expect(world.run.engine.table.process(shell) == nil)
        #expect(world.run.engine.memory.session(of: bot) == nil)
        world.report(bot, .node)
        let tool = world.start(707, .curl, under: bot)

        world.report(agent, .agent)

        #expect(world.session(agent) == engineRoot(agent))
        for key in [bot, tool] {
            #expect(world.session(key) == nil)
            #expect(world.run.engine.memory.session(of: key) == nil)
        }
    }

    /// The shell came into the session of the program its agent ran before, and the memory dropped that. Asked about
    /// again since, it is in none, and that is the moment it passes on: with the way up from it gone, what it starts
    /// has nothing else to say that it was started while the program still to be read ran.
    @Test func `one asked about after its session was dropped passes that moment on when its parent is gone`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .otherAgent)
        let between = world.start(701, .shell, under: agent)
        let shell = world.start(702, .shell, under: between)
        #expect(world.session(shell) == engineRoot(agent, EngineRegistry.otherAgent))
        world.report(agent, EngineProgram.agent.unread)
        _ = world.start(703, .bot)
        _ = world.start(704, .bot)
        world.changeFile(sequence: 2)
        world.exit(between)
        world.exit(world.start(705, .curl))
        #expect(world.run.engine.table.process(between) == nil)
        let tool = world.start(706, .curl, under: shell)
        for key in [agent, shell, tool] {
            #expect(world.session(key) == nil)
        }

        world.report(agent, .agent)

        for key in [agent, shell, tool] {
            #expect(world.session(key) == engineRoot(agent))
        }
    }

    /// Which session an answer names is not exact below a process the memory had let go of, but an answer still changes
    /// only when a program it was asked about under is read. Here the memory dropped the bot's session, so the tool it
    /// started since is in none, and all of that was before the process above came to run the program that is read.
    @Test func `one below a process the memory let go of stays where it is if the program began later`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var world = LateReadings(limits: limits)
        let agent = world.start(700, EngineProgram.node.unread)
        let bot = world.start(701, .bot, under: agent)
        world.report(bot, .shell)
        for pid in 702 ... 704 as ClosedRange<Int32> {
            _ = world.start(pid, .bot)
        }
        #expect(world.run.engine.memory.session(of: bot) == nil)
        let tool = world.start(705, .curl, under: bot)
        #expect(world.session(tool) == nil)
        world.report(agent, EngineProgram.agent.unread)

        world.report(agent, .agent)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(bot) == engineRoot(bot, EngineRegistry.bot))
        #expect(world.session(tool) == nil)
    }

    /// The tool's answer is from before the program above it began, and is final. The shell between was asked about
    /// after that, and both came into the outer session by a walk from below since. That the shell was asked about then
    /// says nothing of the tool, also once the table lets go of the shell and the tool rests on the program itself.
    @Test func `one from before the program began keeps its answer when its parent, asked about since, is gone`() {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = LateReadings(limits: limits)
        let outer = world.start(700, .shell)
        let agent = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: agent)
        let tool = world.start(703, .node, under: shell)
        world.report(agent, EngineProgram.agent.unread)
        world.report(shell, .node)
        world.report(outer, .bot)
        _ = world.start(704, .curl, under: tool)
        world.exit(shell)
        world.exit(world.start(705, .curl))
        #expect(world.run.engine.table.process(shell) == nil)
        #expect(world.session(tool) == nil)
        #expect(world.answer(tool)?.awaitsSignature == false)

        world.report(agent, .agent)

        #expect(world.session(agent) == engineRoot(agent))
        #expect(world.session(tool) == nil)
    }

    /// The shell above came to run the agent, and the tool into its session with it, before the program between them is
    /// read: that one runs the same agent, so it is in that session too, and the tool stays. Nothing is new of it, and
    /// the memory, which had to let go of the tool, does not take it up again.
    @Test func `one that is in the session found already is not worked out again`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 3
        var world = LateReadings(limits: limits)
        let above = world.start(700, .shell)
        let between = world.start(701, EngineProgram.agent.unread, under: above)
        let tool = world.start(702, .shell, under: between)
        world.report(above, .agent)
        world.report(tool, .node)
        for pid in Int32(703) ... 705 {
            _ = world.start(pid, .bot)
        }
        #expect(world.session(tool) == engineRoot(above))
        #expect(world.run.engine.memory.session(of: tool) == nil)
        let before = world.answer(tool)?.attribution

        world.report(between, .agent)

        #expect(world.session(between) == engineRoot(above))
        #expect(world.answer(tool)?.attribution == before)
        #expect(world.run.engine.memory.session(of: tool) == nil)
    }

    /// All but the tool were there before the program began, and the inner agent's session began below it. The tool
    /// came into that session through the shell, and its walk went past the two between. The memory has three places.
    /// What it keeps for the outer agent and those two takes them, and that it let go of the shell on the way says
    /// nothing of where the tool was: its answer stays, but for the doubt of the chain.
    @Test func `what the corrections push out of the memory moves nothing below`() {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 3
        var world = LateReadings(limits: limits)
        let agent = world.start(700, .shell)
        let first = world.start(701, .shell, under: agent)
        let second = world.start(702, .shell, under: first)
        let inner = world.start(703, .shell, under: second)
        let shell = world.start(704, .shell, under: inner)
        world.report(agent, EngineProgram.agent.unread)
        world.report(inner, .otherAgent)
        let tool = world.start(705, .curl, under: shell)

        world.report(agent, .agent)

        for key in [first, second, shell] {
            #expect(world.session(key) == nil)
        }
        #expect(world.session(tool) == engineRoot(inner, EngineRegistry.otherAgent))
        #expect(world.answer(tool)?.attribution.enclosing == SessionChain(sessions: [], leftOut: 0, isComplete: false))
        #expect(world.run.engine.memory.session(of: second) == engineRoot(agent))
    }

    /// A process ran one agent and then another, both below the program read late, and has exited. The engine has let
    /// go of its first session, which only the answer of a tool still names and the memory still keeps a chain of.
    /// That chain lacks the session found as the second one's does, and says so.
    @Test func `the chain of a session the engine dropped is in doubt too if its root went on to another`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 1
        var world = LateReadings(limits: limits)
        let agent = world.start(700, EngineProgram.agent.unread)
        let inner = world.start(701, .otherAgent, under: agent)
        let tool = world.start(702, .curl, under: inner)
        world.exit(tool)
        world.report(inner, .bot)
        world.exit(inner)
        world.exit(world.start(703, .bot))
        #expect(world.kept(inner, EngineRegistry.otherAgent) == nil)
        for key in [inner, tool] {
            #expect(world.answer(key)?.attribution.enclosing?.isComplete == true)
        }

        world.report(agent, .agent)

        for key in [inner, tool] {
            #expect(world.answer(key)?.attribution.enclosing?.isComplete == false)
        }
        #expect(world.run.engine.memory.chain(of: engineRoot(inner, EngineRegistry.otherAgent))?.isComplete == false)
    }

    /// The engine keeps one ended session, so it has let go of the inner agent's, whose chain names the outer one all
    /// the same: nothing is missing in it once the outer agent, which was run again in its own place, is read.
    @Test func `a session the engine dropped keeps a chain that names the one found`() {
        var limits = SessionEngineLimits()
        limits.endedSessionLimit = 1
        var world = LateReadings(limits: limits)
        let outer = world.start(700, .agent)
        world.report(outer, EngineProgram.agent.unread)
        let inner = world.start(701, .otherAgent, under: outer)
        world.exit(inner)
        let bot = world.start(702, .bot)
        world.exit(bot)
        #expect(world.kept(inner, EngineRegistry.otherAgent) == nil)

        world.report(outer, .agent)

        #expect(world.session(outer) == engineRoot(outer))
        #expect(world.answer(inner)?.attribution.enclosing == SessionChain(
            sessions: [engineRoot(outer)], leftOut: 0, isComplete: true
        ))
    }

    /// The tool was there before the shell above it came to run a bot, so the program read is the one it was started
    /// by. The memory has room for two, and lets go of the tool between its correction and its turn: what is corrected
    /// with it takes its place. With the room the engine has by default this never comes.
    @Test(arguments: [nil, 2])
    func `one that the memory lets go of before its turn is asked about anew`(capacity: Int?) {
        var limits = SessionEngineLimits()
        limits.memoryCapacity = capacity
        var world = LateReadings(limits: limits)
        let agent = world.start(700, EngineProgram.agent.unread)
        for pid in 701 ... 703 as ClosedRange<Int32> {
            _ = world.start(pid, .curl, under: agent)
        }
        let shell = world.start(704, .shell, under: agent)
        let tool = world.start(705, .curl, under: shell)
        world.report(shell, .bot)

        world.report(agent, .agent)

        withKnownIssue("A correction is kept in the memory alone until the process has its turn.") {
            #expect(world.session(tool) == engineRoot(agent))
        } when: {
            capacity != nil
        }
    }
}
