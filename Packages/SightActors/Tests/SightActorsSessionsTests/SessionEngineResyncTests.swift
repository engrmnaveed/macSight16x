// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a resync does to sessions (actors-and-agents §4, "A resync"), one rule a test. Second openings have a suite of
/// their own (`SessionEngineReopeningTests`).
@Suite("Session engine: resyncs")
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

    @Test func `a root the resync left out ended inside the gap, and one it reports not before its exit`() throws {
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
        // Another process of its agent may have held it open after that, and left inside the gap too.
        #expect(engine.session(reported)?.end == AgentSession.End(
            lastSeen: exit, foundGone: world.time, isExact: false, isInsideGap: true
        ))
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

    @Test func `what a voided resync reported does not count for the resync that replaces it`() throws {
        // The voided resync reports the agent running; the subscriber falls behind again at once, by a gap of no
        // length, and the resync that replaces it leaves the agent out: it ended inside the gap, however short.
        var world = EngineWorld()
        let root = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let lastSeen = world.time
        world.tick(5)
        let first = try #require(ObservationGap(from: lastSeen, to: world.time, reason: .subscriberFellBehind))
        engine.apply(.gap(first))
        try engine.apply(.appeared(#require(world.records[root])))
        try engine.apply(.gap(#require(ObservationGap(from: first.to, to: first.to, reason: .subscriberFellBehind))))
        engine.apply(.resynchronized)

        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: lastSeen, foundGone: first.to, isExact: false, isInsideGap: true
        ))
    }

    @Test func `a member seen no longer running the agent, after a change of file inside the resync, left in the gap`()
        throws
    {
        // A launcher of the agent exits, so its agent child holds the session open. While the subscriber is behind, the
        // child runs a shell in its place, and the owner changes the registry file before the resync's marker.
        var world = EngineWorld()
        let launcher = world.start(700, .agent)
        let child = world.start(701, .agent, parent: launcher)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let sighted = try #require(world.records[child]?.lastSeen)
        world.tick()
        world.exit(launcher)
        engine.run(world, from: &applied)

        let given = world.time
        world.tick(2)
        world.exec(child, .shell)
        world.tick(3)
        try engine.apply(.gap(#require(ObservationGap(from: given, to: world.time, reason: .subscriberFellBehind))))
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        try engine.apply(.appeared(#require(world.records[child])))
        engine.apply(.resynchronized)

        let session = try #require(engine.session(launcher))
        #expect(session.life == .ended(stillRunning: 1))
        #expect(session.end == AgentSession.End(
            lastSeen: sighted, foundGone: world.time, isExact: false, isInsideGap: true
        ))
    }

    @Test func `a holder whose final record the table let go at the marker left inside the gap`() throws {
        // A table that keeps two exited records: the agent child that held the session open exits inside the lost span,
        // and two later exits push its final record out at the marker, before it is resolved.
        var world = EngineWorld()
        let launcher = world.start(700, .agent)
        let child = world.start(701, .agent, parent: launcher)
        let shells = [world.start(702, .shell), world.start(703, .shell)]
        var limits = SessionEngineLimits()
        limits.exitedLimit = 2
        var engine = Engine.fixture(limits: limits)
        var applied = 0
        engine.run(world, from: &applied)
        let sighted = try #require(world.records[child]?.lastSeen)
        world.tick()
        world.exit(launcher)
        engine.run(world, from: &applied)

        let given = world.time
        for leaving in [child] + shells {
            world.tick()
            world.exit(leaving)
        }
        world.tick(2)
        let finals = try ([child] + shells).map { try ProcessEvent.exited(#require(world.records[$0])) }
        try Self.resync(&engine, &world, since: given, restating: finals)

        #expect(engine.table.process(child) == nil)
        #expect(engine.session(launcher)?.end == AgentSession.End(
            lastSeen: sighted, foundGone: world.time, isExact: false, isInsideGap: true
        ))
    }

    @Test func `an exit the resync carries, found when the subscriber was last given, may not be the end`() throws {
        // A provider that looks at intervals finds the agent gone at the look the subscriber was given last; that exit
        // is lost with the rest, and the resync carries it. A process it had started may have run the agent on, unseen.
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let other = world.start(701, .shell)
        var engine = Engine.fixture(startsAreExact: false)
        var applied = 0
        engine.run(world, from: &applied)
        let sighted = world.time

        world.tick(5)
        world.chdir(other, "/Users/example/dev/storefront")
        engine.run(world, from: &applied)
        world.isExact = false
        world.exit(root)
        let found = world.time
        world.tick(5)
        try Self.resync(&engine, &world, since: found, restating: [
            .exited(#require(world.records[root])),
            .appeared(#require(world.records[other])),
        ])

        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: sighted, foundGone: world.time, isExact: false, isInsideGap: true
        ))
    }
}
