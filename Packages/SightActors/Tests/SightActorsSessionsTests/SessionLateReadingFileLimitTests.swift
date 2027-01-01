// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The stated limits of the correction that take a change of the registry file while a signature is still to be read
/// (actors-and-agents §4). Each is run too with every signature known at once, which says what is right.
@Suite("Session engine: limits of a late reading beside a change of file")
struct SessionLateReadingFileLimitTests {
    private let other = EngineRegistry.otherAgent
    private let bot = EngineRegistry.bot

    /// Seed 1424941. The agent replaces the inner shell in the same look in which the bot starts its tool.
    @Test(arguments: [true, false])
    func `a tool stays with the bot that started it when both shells above run other programs`(isLate: Bool) {
        var world = LateReadings()
        let outer = world.start(272, .shell)
        let inner = world.start(25, .shell, under: outer)
        let lower = world.start(273, isLate ? EngineProgram.bot.unread : .bot, under: inner)
        world.run.world.exec(inner, isLate ? EngineProgram.agent.unread : .agent)
        let tool = world.start(337, .curl, under: lower)
        world.changeFile(sequence: 2)
        world.report(outer, .bot)
        if isLate {
            world.report(lower, .bot)
            world.report(inner, .agent)
        }

        #expect(world.session(inner) == engineRoot(inner))
        #expect(world.session(lower) == engineRoot(lower, bot))
        #expect(world.answer(tool)?.awaitsSignature == false)
        withKnownIssue("The final answer puts the tool in the agent's session instead of the lower bot's.") {
            #expect(world.session(tool) == engineRoot(lower, bot))
        } when: {
            isLate
        }
    }

    /// Of two processes of an agent that only a new file knows, one below the other, the lower one had exited before
    /// that file; the upper one had too, or still runs. Here the upper one started the lower one, and what a walk
    /// brings in through that since is in the upper one's session. It goes with the lower one when the program above
    /// both is read.
    @Test(arguments: [true, false], [true, false])
    func `a limit, what came in through the lower of two of one agent goes with it`(isLate: Bool, isUpperGone: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.bot.unread : .bot)
        let upper = world.start(701, .otherAgent, under: outer)
        let lower = world.start(702, .otherAgent, under: upper)
        world.exit(lower)
        if isUpperGone {
            world.exit(upper)
        }
        world.changeFile(sequence: 3)
        let tool = world.start(703, .curl, under: lower)
        #expect(world.session(tool)?.agent == other)

        world.report(outer, .bot)

        #expect(world.session(lower) == engineRoot(outer, bot))
        #expect(world.answer(tool)?.awaitsSignature == false)
        withKnownIssue("What came in through the lower of two processes of one agent goes with it.") {
            #expect(world.session(tool)?.agent == other)
        } when: {
            isLate
        }
    }

    /// The same where the upper one is read only after the file, and another agent between the two after that.
    @Test(arguments: [true, false])
    func `a limit, what went with the lower one to its own agent goes to the one between`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let upper = world.start(700, isLate ? EngineProgram.otherAgent.unread : .otherAgent)
        let between = world.start(701, isLate ? EngineProgram.bot.unread : .bot, under: upper)
        let lower = world.start(702, .otherAgent, under: between)
        world.exit(lower)
        world.changeFile(sequence: 3)
        let tool = world.start(703, .curl, under: lower)
        world.report(upper, .otherAgent)
        #expect(world.session(tool)?.agent == other)

        world.report(between, .bot)

        #expect(world.session(lower) == engineRoot(between, bot))
        #expect(world.answer(tool)?.awaitsSignature == false)
        withKnownIssue("What came in through the lower of two processes of one agent goes with it.") {
            #expect(world.session(tool)?.agent == other)
        } when: {
            isLate
        }
    }

    /// An agent process joined the session of one of its agent above. When the program between them is read, a file no
    /// longer knows that agent, so nothing says that the process had begun one of its own. Here the file comes in the
    /// very moment of the reading.
    @Test(arguments: [true, false])
    func `a limit, one that no file knows any more as the program above is read is in its session`(isLate: Bool) {
        var world = LateReadings()
        let outer = world.start(700, .otherAgent)
        let between = world.start(701, isLate ? EngineProgram.bot.unread : .bot, under: outer)
        let agent = world.start(702, .otherAgent, under: between)

        world.run.world.exec(between, .bot)
        world.run.engine.apply(world.run.world.events[world.run.applied])
        world.run.applied += 1
        world.changeFile(sequence: 2, knowsOther: false)

        #expect(world.session(between) == engineRoot(between, bot))
        #expect(world.answer(agent)?.awaitsSignature == false)
        withKnownIssue("No file knew the agent any more as the program above was read.") {
            #expect(world.session(agent) == engineRoot(agent, other))
        } when: {
            isLate
        }
    }

    /// A walk gave a session to an agent that had exited before a file knew it. Another process it had started is told
    /// only after the program above is read, and once a newer file no longer knows the agent.
    @Test(arguments: [true, false])
    func `a limit, one told late below an exited agent that no file knows any more`(isLate: Bool) {
        var world = LateReadings()
        world.changeFile(sequence: 2, knowsOther: false)
        let outer = world.start(700, isLate ? EngineProgram.bot.unread : .bot)
        let agent = world.start(701, .otherAgent, under: outer)
        world.exit(agent)
        world.changeFile(sequence: 3)
        let shell = world.start(702, .shell, under: agent)
        world.changeFile(sequence: 4, knowsOther: false)
        world.report(outer, .bot)

        let below = world.start(703, .curl, under: shell)
        let toldLate = world.start(704, .curl, under: agent)

        for key in [shell, below] {
            #expect(world.session(key) == engineRoot(agent, other))
        }
        #expect(world.answer(toldLate)?.awaitsSignature == false)
        withKnownIssue("Nothing says any more that the exited process was an agent.") {
            #expect(world.session(toldLate) == engineRoot(agent, other))
        } when: {
            isLate
        }
    }
}
