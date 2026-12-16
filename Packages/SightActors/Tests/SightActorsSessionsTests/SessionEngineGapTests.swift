// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a gap in observation and a resync do to sessions (actors-and-agents §4, "Gaps and a resync"), one rule a test.
@Suite("Session engine: gaps and resyncs")
struct SessionEngineGapTests {
    /// The subscriber falls behind from the world's latest moment to `seconds` later, and is given a resync of `records`
    /// as they stand then, and the marker.
    static func resync(
        _ engine: inout Engine,
        _ world: inout EngineWorld,
        after seconds: TimeInterval = 5,
        restating records: [ProcessEvent]
    ) throws {
        let from = world.time
        world.tick(seconds)
        try engine.apply(.gap(#require(ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind))))
        records.forEach { engine.apply($0) }
        engine.apply(.resynchronized)
    }

    @Test func `a process whose exit was known before a resync keeps the answer it had while it ran`() throws {
        // A shell exits under a program that runs no agent; then the program runs the agent in its place.
        var world = EngineWorld()
        let node = world.start(700, .node)
        let shell = world.start(701, .shell, parent: node)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(shell)
        world.tick()
        world.exec(node, .agent)
        engine.run(world, from: &applied)
        #expect(engine.answer(for: shell)?.attribution.session == nil)

        // The resync restates the agent as it stands. The shell exited before the agent ran: it is not news, and is
        // not taken into a session it never ran in.
        try Self.resync(&engine, &world, restating: [.appeared(#require(world.records[node]))])

        #expect(engine.answer(for: shell)?.attribution.session == nil)
        #expect(engine.session(node)?.counts.joined == 0)
    }
}
