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

    /// How a process that runs the other agent some time after a gap came to be known as that agent.
    struct KnownLater {
        var name: String
        /// What it was seen to run before the gap, if it was reported then.
        var before: EngineProgram?
        /// What it was seen to run the moment after the gap.
        var after: EngineProgram
        /// It started before the gap all the same: over the provider's limit of records, it was held back.
        var wasHeldBack = false
        /// Known by a file that comes another moment later, not by what is read of it then.
        var needsANewFile = false
        var countsTheGap: Bool
    }

    @Test(arguments: [
        KnownLater(name: "read late", before: .otherAgent.unread, after: .otherAgent.unread, countsTheGap: true),
        KnownLater(
            name: "known to a new file", before: .otherAgent, after: .otherAgent, needsANewFile: true,
            countsTheGap: true
        ),
        KnownLater(name: "held back", after: .otherAgent, wasHeldBack: true, countsTheGap: true),
        // The engine keeps no time of the change, so this one takes the stricter reading.
        KnownLater(
            name: "a shell ran it after the gap, read late", before: .shell, after: .otherAgent.unread,
            countsTheGap: true
        ),
        KnownLater(name: "a shell ran it after the gap", before: .shell, after: .otherAgent, countsTheGap: false),
        KnownLater(name: "started after the gap, read late", after: .otherAgent.unread, countsTheGap: false),
    ])
    func `a session found after a gap counts it if its agent may have run inside it`(row: KnownLater) throws {
        var world = EngineWorld()
        var engine = Engine.fixture(registry: EngineRegistry.matcher(other: !row.needsANewFile))
        var applied = 0
        world.start(600, .shell)
        let reported = row.before.map { world.start(700, $0) }
        engine.run(world, from: &applied)
        let before = world.time
        let gap = try Self.gap(&engine, &world, 30)

        world.tick()
        let key = reported ?? world.start(700, row.after)
        if reported != nil {
            world.exec(key, row.after, cwd: "/Users/example/dev/storefront")
        } else if row.wasHeldBack {
            world.records[key]?.firstSeen = before
            world.events[world.events.count - 1] = try .appeared(#require(world.records[key]))
        }
        engine.run(world, from: &applied)

        world.tick()
        if row.needsANewFile {
            engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        }
        world.exec(key, .otherAgent, cwd: "/Users/example")
        engine.run(world, from: &applied)

        let session = try #require(engine.session(key, EngineRegistry.otherAgent), "\(row.name)")
        let counted = AgentSession.Gaps(count: 1, latest: gap)
        #expect(session.gaps == (row.countsTheGap ? counted : AgentSession.Gaps()), "\(row.name)")
        #expect(session.boundsAreKnown == !row.countsTheGap, "\(row.name)")
    }

    /// Inside the gap a shell runs one agent, which runs another in its place. Nobody saw the first, so the second's
    /// session began inside a session the engine never knew of. A resync shows the second, and its signature is read
    /// then or a moment later: either way the session's bounds are not known.
    @Test(arguments: [true, false])
    func `an agent a resync shows may have begun inside another's session, whenever it is read`(readLate: Bool) throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let key = world.start(700, .shell)
        engine.run(world, from: &applied)
        let given = world.time
        world.tick()
        world.exec(key, .agent)
        world.tick()
        world.exec(key, readLate ? EngineProgram.otherAgent.unread : .otherAgent)
        world.tick()
        try SessionEngineResyncTests.resync(&engine, &world, since: given, restating: [
            .appeared(#require(world.records[key])),
        ])
        applied = world.events.count
        world.tick()
        world.exec(key, .otherAgent)
        engine.run(world, from: &applied)

        let session = try #require(engine.session(key, EngineRegistry.otherAgent))
        #expect(session.gaps.count == 1)
        #expect(!session.chain.isComplete && !session.boundsAreKnown)
    }

    /// The same through the service, for a program a registry file lists and one the person said is an agent.
    @Test(.hangCeiling, arguments: [true, false])
    func `the service counts the gap an agent ran in before it was read`(byTheAnswer: Bool) async throws {
        var harness = await AnsweredHarness(
            ScriptedAnswers(byTheAnswer ? [ToldFixture.helper: .agent] : [:]),
            registry: ToldFixture.matcher(byTheAnswer ? .nothing : .agent)
        )
        await harness.settle([.resynchronized])
        let early = harness.world.start(700, EngineProgram.helper.unread)
        await harness.settle()
        let from = harness.world.time
        harness.world.tick(30)
        let gap = try #require(ObservationGap(from: from, to: harness.world.time, reason: .sourceFailed))
        await harness.settle([.gap(gap)])
        harness.world.tick()
        let later = harness.world.start(701, EngineProgram.helper.unread)
        await harness.settle()
        harness.world.tick()
        harness.world.exec(early, .helper)
        harness.world.exec(later, .helper)
        await harness.settle()

        let ranInIt = try #require(await harness.session(early))
        #expect(ranInIt.gaps == AgentSession.Gaps(count: 1, latest: gap) && !ranInIt.boundsAreKnown)
        let startedAfter = try #require(await harness.session(later))
        #expect(startedAfter.gaps == AgentSession.Gaps() && startedAfter.boundsAreKnown)
        await harness.sessions.service.stop()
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
