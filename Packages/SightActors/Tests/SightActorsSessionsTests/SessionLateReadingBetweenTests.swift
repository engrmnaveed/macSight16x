// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What lies below a process that has begun a session of its own by the time a program above it is read
/// (actors-and-agents §4, "Members"). That process stays where it is, and what came past it or through it before does
/// not go by that. Each is run too with every signature known at once.
@Suite("Session engine: a late reading above a process in a session of its own")
struct SessionLateReadingBetweenTests {
    private let other = EngineRegistry.otherAgent
    private let bot = EngineRegistry.bot

    /// A walk brought the shell and its tool into the session of an agent that had exited before a new file knew it.
    /// The shell has run another agent in its place since, so the tool alone is left there, below the shell. It stays,
    /// and what it starts afterwards is there too.
    @Test(arguments: [true, false])
    func `one in an exited agent's session stays though the process between has begun its own`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.bot.unread : .bot)
        let agent = world.start(701, .otherAgent, under: outer)
        world.exit(agent)
        world.changeFile(sequence: 3)
        let shell = world.start(702, .shell, under: agent)
        let tool = world.start(703, .curl, under: shell)
        world.report(shell, .agent)
        for key in [shell, tool] {
            #expect(world.session(key) == (key == tool ? engineRoot(agent, other) : engineRoot(shell)))
        }

        world.report(outer, .bot)
        let after = world.start(704, .curl, under: tool)

        #expect(world.session(agent) == engineRoot(outer, bot))
        #expect(world.session(shell) == engineRoot(shell))
        #expect(world.session(tool) == engineRoot(agent, other))
        #expect(world.session(after) == engineRoot(agent, other))
    }

    /// The same with one more process of an agent between the two, and the lowest asked about again since.
    @Test(arguments: [true, false])
    func `one in an exited agent's session stays below two that have begun their own`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.bot.unread : .bot)
        let agent = world.start(701, .otherAgent, under: outer)
        world.exit(agent)
        world.changeFile(sequence: 3)
        let upper = world.start(702, .shell, under: agent)
        let lower = world.start(703, .shell, under: upper)
        let tool = world.start(704, .curl, under: lower)
        world.report(lower, .agent)
        world.report(upper, .pathAgent)
        world.report(tool, .node)

        world.report(outer, .bot)

        #expect(world.session(lower) == engineRoot(lower))
        #expect(world.session(tool) == engineRoot(agent, other))
    }

    /// A shell came into the session of the outer agent before the process above it ran another agent in its place, so
    /// what the shell starts afterwards is in the outer one's session too. So is a tool below it that was started
    /// through an agent no file knew yet, though that one has begun a session of its own with a new file since. It is
    /// the same whichever of the two programs above is read first.
    @Test(arguments: [true, false], [[700, 701], [701, 700]] as [[Int32]])
    func `one below an agent is where the process above that one was`(isLate: Bool, order: [Int32]) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.bot.unread : .bot)
        let inner = world.start(701, .shell, under: outer)
        let shell = world.start(702, .shell, under: inner)
        world.report(inner, isLate ? EngineProgram.agent.unread : .agent)
        let agent = world.start(703, .otherAgent, under: shell)
        let tool = world.start(704, .curl, under: agent)
        world.changeFile(sequence: 3)

        for pid in order {
            world.report(pid == 700 ? outer : inner, pid == 700 ? .bot : .agent)
        }

        #expect(world.session(shell) == engineRoot(outer, bot))
        #expect(world.session(agent) == engineRoot(agent, other))
        #expect(world.session(tool) == engineRoot(outer, bot))
        #expect(world.answer(tool)?.awaitsSignature == false)
    }
}
