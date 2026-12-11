// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// How the engine reads a stream's events: what is a change of program, where a moment ends, and which moment an exit
// belongs to (actors-and-agents §4, "Order").

@Suite("Session engine: events and moments")
struct SessionEngineEventsTests {
    @Test func `a change of signature alone is a change of program, and a change of folder is not`() throws {
        var world = EngineWorld()
        let root = world.start(700, .pathAgent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        // The file at the same path, signed otherwise: still that agent's by its path, and a new program.
        world.tick()
        world.exec(root, EngineProgram(path: EngineProgram.pathAgent.path, signing: EngineProgram.node.signing))
        let replaced = world.time
        engine.run(world, from: &applied)
        let session = try #require(engine.session(root, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(session.activity.latest(.process) == .known(replaced))

        world.tick()
        world.chdir(root, "/Users/example/dev/elsewhere")
        engine.run(world, from: &applied)
        let later = try #require(engine.session(root, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(
            later.activity.latest(.process) == .known(replaced),
            "a change of folder is not activity of the process"
        )
    }

    @Test func `a gap ends the moment, so an exit just before it ends its session at the exit`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        world.tick()
        world.exit(root)
        let exitedAt = world.time
        engine.apply(world.events[applied])
        #expect(engine.session(root)?.life == .running(heldOpenBy: .root), "its moment is not over yet")

        // The gap is long enough for the table to let the exited record go.
        let gap = try #require(ObservationGap(
            from: exitedAt,
            to: exitedAt.addingTimeInterval(120),
            reason: .notRunning
        ))
        engine.apply(.gap(gap))

        #expect(engine.session(root)?.end == AgentSession.End(lastSeen: exitedAt, foundGone: exitedAt, isExact: true))
        #expect(engine.table.process(root) == nil)
    }

    @Test func `an exit belongs to the moment it was found, not to the process's last sighting`() throws {
        // The provider sees exits late: the root was last seen at the start, and found gone four seconds after.
        var world = EngineWorld()
        world.isExact = false
        let root = world.start(700, .agent)
        let seen = world.time
        var engine = Engine.fixture(startsAreExact: false)
        var applied = 0
        engine.run(world, from: &applied)

        world.tick(4)
        world.exit(root)
        let found = world.time
        engine.run(world, from: &applied)

        let session = try #require(engine.session(root))
        #expect(session.end == AgentSession.End(lastSeen: seen, foundGone: found, isExact: false))
        #expect(session.activity.latest(.process) == .known(found))
    }
}
