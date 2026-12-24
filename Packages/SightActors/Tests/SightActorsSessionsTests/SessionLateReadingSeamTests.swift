// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What the seam says while a program that started others is read (`SessionSource`, actors-and-agents §4): no answer
/// that the reading may change is given meanwhile, a reader is told of the correction once, and the provider is asked
/// to watch the right processes.
@Suite("Session seam: a program read after it started others")
struct SessionLateReadingSeamTests {
    @Test func `from the reading until its moment is over, what rests on it is not yet resolved, and nothing else`() {
        var driver = SeamDriver()
        let shell = driver.world.start(700, .shell)
        let before = driver.world.start(701, .node, parent: shell)
        driver.run()
        driver.world.tick()
        driver.world.exec(shell, EngineProgram.agent.unread)
        let child = driver.world.start(702, .shell, parent: shell)
        let below = driver.world.start(703, .curl, parent: child)
        let other = driver.world.start(704, .curl)
        driver.run()
        driver.world.tick()

        driver.world.exec(shell, .agent)
        driver.run(settling: false)

        for key in [shell, child, below] {
            #expect(driver.seam.attribution(of: key) == .notYetResolved)
        }
        #expect(SessionAttributionTests.answeredNone(driver.seam.attribution(of: before)))
        #expect(SessionAttributionTests.answeredNone(driver.seam.attribution(of: other)))
        driver.seam.settle()
        for key in [shell, child, below] {
            #expect(SessionAttributionTests.session(driver.seam.attribution(of: key)) == engineRoot(shell))
        }
        #expect(SessionAttributionTests.answeredNone(driver.seam.attribution(of: before)))
    }

    @Test func `news that is no reading holds back no other's answer`() {
        var driver = SeamDriver()
        let agent = driver.world.start(700, EngineProgram.agent.unread)
        let child = driver.world.start(701, .shell, parent: agent)
        driver.run()
        driver.world.tick()

        driver.world.chdir(agent, "/Users/example/dev/other")
        driver.run(settling: false)

        #expect(driver.seam.attribution(of: agent) == .notYetResolved)
        #expect(SessionAttributionTests.answeredNone(driver.seam.attribution(of: child)))
    }

    @Test func `an answer says that it is not final until every program it rests on is read, or has gone unread`() {
        var driver = SeamDriver()
        let above = driver.world.start(700, EngineProgram.shell.unread)
        let shell = driver.world.start(701, EngineProgram.shell.unread, parent: above)
        let child = driver.world.start(702, .curl, parent: shell)
        func awaits() -> [Bool?] {
            [above, shell, child].map { driver.seam.engine.answer(for: $0)?.awaitsSignature }
        }
        driver.run()
        #expect(awaits() == [true, true, true])
        driver.world.tick()
        driver.world.exec(shell, .shell)
        driver.run()
        #expect(awaits() == [true, true, true])
        driver.world.tick()
        driver.world.exit(above)
        driver.run()
        #expect(awaits() == [false, false, false])
    }

    /// An agent below many programs that are still to be read began a session of its own, which none of them decides.
    /// Past so many that is not looked for, and the answer is said to be open. All are in another agent's session, or
    /// the memory would keep nothing for the one below: its walk is cut.
    @Test func `an answer below more unread programs than are asked about is not final`() {
        for (count, isOpen) in [(Engine.longestWay, false), (Engine.longestWay + 1, true)] {
            var driver = SeamDriver()
            let outer = driver.world.start(699, .otherAgent)
            var above: [ProcessKey] = []
            for index in 0 ..< count {
                above.append(driver.world.start(
                    Int32(1000 + index), EngineProgram.shell.unread, parent: above.last ?? outer
                ))
            }
            let agent = driver.world.start(700, .agent, parent: above.last)
            driver.run()
            #expect(driver.seam.engine.answer(for: agent)?.attribution.session == engineRoot(agent))
            #expect(driver.seam.engine.answer(for: agent)?.awaitsSignature == isOpen)

            driver.world.tick()
            above.forEach { driver.world.exec($0, .shell) }
            driver.run()
            #expect(driver.seam.engine.answer(for: agent)?.awaitsSignature == false)
        }
    }

    @Test func `a reader is told of each session once, with the counts as they are then`() throws {
        var driver = SeamDriver()
        driver.subscribe(1)
        let outer = driver.world.start(700, .otherAgent)
        let agent = driver.world.start(701, EngineProgram.agent.unread, parent: outer)
        for pid in 702 ..< 706 as Range<Int32> {
            driver.world.start(pid, .curl, parent: agent)
        }
        driver.run()
        _ = driver.read(1)
        driver.world.tick()

        driver.world.exec(agent, .agent)
        driver.run()

        let events = driver.read(1)
        #expect(SeamDriver.shape(events).sorted() == ["changed 700", "opened 701"])
        let sessions = Dictionary(uniqueKeysWithValues: events.compactMap(\.session).map { ($0.root.process, $0) })
        let left = try #require(sessions[outer])
        let found = try #require(sessions[agent])
        #expect(left == driver.session(outer, EngineRegistry.otherAgent))
        #expect(found == driver.session(agent))
        // The agent itself joined the outer session before it was known to run one of its own.
        #expect((left.counts.joined, left.counts.membersRunning) == (1, 0))
        #expect((found.counts.joined, found.counts.membersRunning) == (4, 4))
        #expect(found.gaps == AgentSession.Gaps())
        #expect(!found.firstSeenIsStart)
        #expect(driver.violations(1).isEmpty)
    }

    /// A process that runs the outer session's agent was a member of it, and is found to have been in the one between
    /// all along: a session of its own. Once the outer one has ended, it is still watched, for its own.
    @Test func `an agent process whose session is another one now is watched for that one`() {
        var driver = SeamDriver()
        let outer = driver.world.start(700, .otherAgent)
        let between = driver.world.start(701, EngineProgram.agent.unread, parent: outer)
        let inner = driver.world.start(702, .otherAgent, parent: between)
        driver.run()
        driver.world.tick()

        driver.world.exec(between, .agent)
        driver.run()
        driver.world.tick()
        driver.world.exit(outer)
        driver.run()

        #expect(driver.session(outer, EngineRegistry.otherAgent)?.life.isEnded == true)
        #expect(driver.seam.attention.focus == [between, inner])
    }

    /// The program began inside a gap. What the resync shows for the first time may have started before it or after,
    /// and is taken as started by it, as at one look; what was known before the gap was there before.
    @Test func `of a program that began inside a gap, what was there before the gap stays where it was`() throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let shell = world.start(700, .shell)
        let before = world.start(701, .node, parent: shell)
        engine.run(world, from: &applied)
        let from = world.time
        world.tick(2)
        world.exec(shell, EngineProgram.agent.unread)
        let after = world.start(702, .curl, parent: shell)
        world.tick(2)
        applied = world.events.count
        try SessionEngineResyncTests.resync(&engine, &world, since: from, restating: [shell, before, after].map {
            try .appeared(#require(world.records[$0]))
        })
        #expect(engine.answer(for: after)?.awaitsSignature == true)
        #expect(engine.answer(for: before)?.awaitsSignature == false)
        world.tick()

        world.exec(shell, .agent)
        engine.run(world, from: &applied)

        #expect(engine.answer(for: after)?.attribution.session == engineRoot(shell))
        #expect(engine.answer(for: before)?.attribution.session == nil)
    }
}
