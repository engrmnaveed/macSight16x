// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// What the engine keeps, and how a doubt about a session's bounds stays with it.

@Suite("Session engine: what is kept, and doubt")
struct SessionEngineBoundsTests {
    @Test func `ended sessions past the limit are dropped and counted, and their projects forgotten`() throws {
        var world = EngineWorld()
        var engine = Engine.fixture(limits: { var limits = SessionEngineLimits()
            limits.endedSessionLimit = 2
            return limits
        }())
        var applied = 0
        var roots: [ProcessKey] = []
        for index in 0 ..< 5 {
            world.tick()
            let root = world.start(Int32(700 + index), .agent, cwd: "/Users/example/dev/project-\(index)")
            if index == 0 {
                // A server the first agent leaves running keeps its ended session from being dropped.
                world.start(800, .node, parent: root)
            }
            roots.append(root)
            world.tick()
            world.exit(root)
            engine.run(world, from: &applied)
        }

        #expect(engine.endedSessionsDropped == 2)
        #expect(Set(engine.sessions.keys.map(\.process)) == [roots[0], roots[3], roots[4]])
        let folder = ProjectFixture.observed("/Users/example/dev/project-1")
        #expect(try engine.ledger.identifier(of: #require(ProjectFixture.rule.finding(for: folder).folder)) == nil)
        #expect(engine.projectHolders.count == 3)
    }

    @Test func `a chain that left sessions out says so, and its bounds are not known`() throws {
        // Two agents started inside each other, five deep: the innermost's chain lists four and leaves one out.
        var world = EngineWorld()
        var parent: ProcessKey?
        for depth in 0 ..< 6 {
            parent = world.start(Int32(700 + depth), depth % 2 == 0 ? .agent : .otherAgent, parent: parent)
        }
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let innermost = try #require(parent)
        let inner = try #require(engine.session(innermost, EngineRegistry.otherAgent))
        #expect(inner.chain.isComplete && inner.chain.leftOut == 1)
        #expect(!inner.boundsAreKnown)
    }

    @Test func `after the memory dropped a root, the session it left is still in the new session's bounds`() throws {
        // The agent's root runs the path agent in its place after four other agents pushed it out of a small memory,
        // so the new session's chain cannot name it. The engine saw it leave, and keeps it in the bounds.
        var world = EngineWorld()
        let root = world.start(700, .agent)
        world.tick()
        for pid in 800 ..< 804 {
            world.start(Int32(pid), .otherAgent)
        }
        world.tick()
        world.exec(root, .pathAgent)
        var limits = SessionEngineLimits()
        limits.memoryCapacity = 3
        var engine = Engine.fixture(limits: limits)
        var applied = 0
        engine.run(world, from: &applied)

        let left = engineRoot(root)
        let session = try #require(engine.session(root, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(engine.memory.evictions > 0)
        #expect(session.replaced == left && !session.chain.sessions.contains(left))
        #expect(session.bounds.contains(left))
        #expect(!session.boundsAreKnown)
    }

    @Test func `a session's chain is in doubt for good once an answer doubts it or gives another`() throws {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        var session = try #require(engine.session(agent))
        let other = SessionChain(sessions: [engineRoot(world.start(600, .agent))], leftOut: 2, isComplete: true)

        session.take(SessionChain.none)
        #expect(session.chain == SessionChain.none)
        session.take(other)
        #expect(session.chain == SessionChain(sessions: [], leftOut: 2, isComplete: false))
        session.take(SessionChain.none)
        #expect(!session.chain.isComplete)
    }
}
