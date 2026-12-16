// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a resync and a second opening do to sessions (actors-and-agents §4, "A resync", "A second opening"), one rule a
/// test.
@Suite("Session engine: resyncs and second openings")
struct SessionEngineResyncTests {
    /// The subscriber falls behind from `given`, the last moment it was given, to the world's time, or from the world's
    /// time to `seconds` later; and is given a resync of `records` as they stand then, and the marker.
    static func resync(
        _ engine: inout Engine,
        _ world: inout EngineWorld,
        since given: Date? = nil,
        after seconds: TimeInterval = 5,
        restating records: [ProcessEvent]
    ) throws {
        let from = given ?? world.time
        if given == nil {
            world.tick(seconds)
        }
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

    @Test func `a root the resync left out ended inside the gap; one it reports ended ends at that exit`() throws {
        var world = EngineWorld()
        let leftOut = world.start(700, .agent)
        let reported = world.start(701, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let lastSeen = world.time

        world.tick(2)
        world.exit(leftOut)
        world.exit(reported)
        let exit = world.time
        world.tick(3)
        try Self.resync(&engine, &world, since: lastSeen, restating: [.exited(#require(world.records[reported]))])

        #expect(engine.session(leftOut)?.end == AgentSession.End(
            lastSeen: lastSeen, foundGone: world.time, isExact: false, isInsideGap: true
        ))
        #expect(engine.session(reported)?.end == AgentSession.End(lastSeen: exit, foundGone: exit, isExact: true))
    }

    @Test func `a member that stopped running the agent while the subscriber was behind left inside the gap`() throws {
        // A launcher runs the agent and starts a child of the same agent, which holds the session open once the
        // launcher has exited. While the subscriber is behind, the child runs a shell in its place.
        var world = EngineWorld()
        let launcher = world.start(700, .agent)
        let child = world.start(701, .agent, parent: launcher)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(launcher)
        engine.run(world, from: &applied)
        #expect(engine.session(launcher)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        let sighted = try #require(world.records[child]?.lastSeen)

        let given = world.time
        world.tick(2)
        world.exec(child, .shell)
        world.tick(3)
        try Self.resync(&engine, &world, since: given, restating: [.appeared(#require(world.records[child]))])

        let session = try #require(engine.session(launcher))
        #expect(session.life == .ended(stillRunning: 1))
        #expect(session.end == AgentSession.End(
            lastSeen: sighted, foundGone: world.time, isExact: false, isInsideGap: true
        ))
    }

    @Test func `a root seen running another agent at a resync starts a session whose chain may be incomplete`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let given = world.time
        world.tick()
        world.exec(root, .otherAgent)
        try Self.resync(&engine, &world, since: given, restating: [.appeared(#require(world.records[root]))])

        let other = try #require(engine.session(root, EngineRegistry.otherAgent))
        #expect(other.chain == SessionChain(sessions: [engineRoot(root)], leftOut: 0, isComplete: false))
        #expect(!other.boundsAreKnown && !other.firstSeenIsStart)
        // The session it left keeps the chain it was given, and goes on while its root runs.
        let left = try #require(engine.session(root))
        #expect(left.chain == .none && left.rootNowIn == other.root)
        #expect(left.gaps.count == 1 && other.gaps.count == 1)
    }

    @Test func `an agent process first seen at a resync holds the session open, as at one look, though its root left`()
        throws
    {
        // Whether the agent began before or after its root exited is not known: as at one look, it joined first.
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let server = world.start(701, .tmux, parent: root)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let given = world.time
        world.tick()
        let again = world.start(702, .agent, parent: server)
        world.exit(root)
        try Self.resync(&engine, &world, since: given, restating: [
            .exited(#require(world.records[root])),
            .appeared(#require(world.records[server])),
            .appeared(#require(world.records[again])),
        ])

        #expect(engine.session(root)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(engine.answer(for: again)?.attribution.session == engineRoot(root))
        #expect(engine.session(again) == nil)
    }

    @Test func `a resync voided by falling behind again counts both gaps`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let from = world.time
        world.tick(2)
        let first = try #require(ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind))
        engine.apply(.gap(first))
        try engine.apply(.appeared(#require(world.records[root])))
        try Self.resync(&engine, &world, after: 2, restating: [.appeared(#require(world.records[root]))])

        let session = try #require(engine.session(root))
        #expect(session.gaps.count == 2 && session.gaps.latest?.from == first.to)
        #expect(session.life == .running(heldOpenBy: .root))
    }

    /// A world with an agent that keeps running and one that exits, and the engine that followed it.
    struct SecondOpening {
        var world = EngineWorld()
        var engine = Engine.fixture()
        let stays: ProcessKey
        let goes: ProcessKey

        init() {
            stays = world.start(700, .agent)
            goes = world.start(701, .agent)
            var applied = 0
            engine.run(world, from: &applied)
        }
    }

    @Test func `a second opening is read as a resync after a gap of the owner's reason`() throws {
        var start = SecondOpening()
        let given = start.world.time
        // The owner subscribes again. While it was not subscribed, one agent exited and another started.
        start.world.tick(20)
        start.world.exit(start.goes)
        let started = start.world.start(702, .agent)
        var engine = start.engine
        engine.beginOpening(after: .notRunning)
        try engine.apply(.appeared(#require(start.world.records[start.stays])))
        #expect(engine.isInRun && engine.session(started) == nil)
        try engine.apply(.appeared(#require(start.world.records[started])))
        engine.apply(.resynchronized)

        let gap = try #require(ObservationGap(from: given, to: start.world.time, reason: .notRunning))
        #expect(!engine.isInRun)
        #expect(engine.session(start.stays)?.life == .running(heldOpenBy: .root))
        #expect(engine.session(start.stays)?.gaps == AgentSession.Gaps(count: 1, latest: gap))
        #expect(engine.session(start.goes)?.end == AgentSession.End(
            lastSeen: given, foundGone: start.world.time, isExact: false, isInsideGap: true
        ))
        let found = try #require(engine.session(started))
        #expect(!found.firstSeenIsStart && !found.chain.isComplete && found.gaps.count == 1)
    }

    @Test func `a second opening gives the sessions a resync of the same records gives`() throws {
        let start = SecondOpening()
        var world = start.world
        let given = world.time
        world.tick(20)
        world.exit(start.goes)
        let started = world.start(702, .agent, parent: start.stays)
        let opening = try [start.stays, started].map { try ProcessEvent.appeared(#require(world.records[$0])) }

        var reopened = start.engine
        reopened.beginOpening(after: .subscriberFellBehind)
        opening.forEach { reopened.apply($0) }
        reopened.apply(.resynchronized)
        var resynced = start.engine
        try resynced.apply(.gap(#require(ObservationGap(from: given, to: world.time, reason: .subscriberFellBehind))))
        opening.forEach { resynced.apply($0) }
        resynced.apply(.resynchronized)

        #expect(reopened.sessions == resynced.sessions)
        #expect(reopened.tracked.mapValues(\.answer) == resynced.tracked.mapValues(\.answer))
        #expect(reopened.table == resynced.table)
    }
}
