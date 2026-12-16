// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a gap in observation does to sessions (actors-and-agents §4, "Gaps"), one rule a test. Resyncs have a suite of
/// their own (`SessionEngineResyncTests`).
@Suite("Session engine: gaps")
struct SessionEngineGapTests {
    /// The provider stops observing for `seconds` from the world's latest moment, and starts no resync after.
    static func gap(
        _ engine: inout Engine,
        _ world: inout EngineWorld,
        _ seconds: TimeInterval,
        reason: GapReason = .fellBehind
    ) throws -> ObservationGap {
        let from = world.time
        world.tick(seconds)
        let gap = try #require(ObservationGap(from: from, to: world.time, reason: reason))
        engine.apply(.gap(gap))
        return gap
    }

    @Test func `a gap counts against every session going on, never one that ended before it`() throws {
        var world = EngineWorld()
        let going = world.start(700, .agent)
        let over = world.start(701, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(over)
        engine.run(world, from: &applied)

        let first = try Self.gap(&engine, &world, 30)
        let second = try Self.gap(&engine, &world, 30, reason: .sourceFailed)

        #expect(engine.session(going)?.gaps == AgentSession.Gaps(count: 2, latest: second))
        #expect(engine.session(over)?.gaps == AgentSession.Gaps())
        #expect(first.to == second.from)
    }

    @Test func `a gap ends no session and gives no exit: a root found gone after it ended inside it`() throws {
        // A provider that looks at intervals: an exit is found at a look, not exactly, with the last sighting before.
        var world = EngineWorld()
        let root = world.start(700, .agent)
        var engine = Engine.fixture(startsAreExact: false)
        var applied = 0
        engine.run(world, from: &applied)
        let lastSeen = world.time

        let gap = try Self.gap(&engine, &world, 30)
        engine.settle()
        #expect(engine.session(root)?.life == .running(heldOpenBy: .root))
        #expect(engine.table.process(root)?.exit == nil)

        world.isExact = false
        world.exit(root)
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: lastSeen, foundGone: gap.to, isExact: false, isInsideGap: true
        ))
    }

    @Test func `an end found after a gap, from a process seen after it, is not inside it`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        var engine = Engine.fixture(startsAreExact: false)
        var applied = 0
        engine.run(world, from: &applied)
        _ = try Self.gap(&engine, &world, 30)
        world.tick()
        world.chdir(root, "/Users/example/dev/storefront")
        world.tick()
        let seen = world.time
        world.isExact = false
        world.exit(root)
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: seen.addingTimeInterval(-1), foundGone: seen, isExact: false
        ))
    }

    @Test func `a session first seen when a gap ended may have begun inside it, and one seen later did not`() throws {
        var world = EngineWorld()
        let early = world.start(700, .shell)
        let later = world.start(701, .shell)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        // Seen running the agent at the moment the gap ended: it may have run other agents in its place inside it.
        let gap = try Self.gap(&engine, &world, 30)
        world.exec(early, .agent)
        world.tick()
        world.exec(later, .agent)
        engine.run(world, from: &applied)

        let found = try #require(engine.session(early))
        #expect(found.gaps == AgentSession.Gaps(count: 1, latest: gap))
        #expect(!found.chain.isComplete && !found.boundsAreKnown)
        let seen = try #require(engine.session(later))
        #expect(seen.gaps == AgentSession.Gaps())
        #expect(seen.chain == .none && seen.boundsAreKnown)
    }

    @Test func `quiet is counted from the end of the latest gap, never from before it`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let other = world.start(701, .shell)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        // A source that can tell working from waiting feeds the session (connections, from M2-07).
        engine.sessions[engineRoot(root)]?.activity.cover(.connection)

        let gap = try Self.gap(&engine, &world, 400)
        world.tick(200)
        world.chdir(other, "/Users/example/dev/storefront")
        engine.run(world, from: &applied)

        // Ten minutes after the last activity, but only 200 seconds after the gap ended: not idle yet.
        #expect(engine.idleness(of: engineRoot(root)) == .notIdle(quietSince: gap.to))
        world.tick(101)
        world.chdir(other, "/Users/example/dev/acme-api")
        engine.run(world, from: &applied)
        #expect(engine.idleness(of: engineRoot(root)) == .idle(since: gap.to))
    }
}
