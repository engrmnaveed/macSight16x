// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What an end says once a gap counts against its session (actors-and-agents §4, "End"), one rule a test: it is exact
/// only if the session is known to have gone on until the very moment its last process left, which its root's own exit
/// after the gap shows. Any other end is a window, from the last moment the session is known to have gone on.
@Suite("Session engine: an end after a gap")
struct SessionEngineEndAfterGapTests {
    /// An agent that started a second process of itself, which holds the session open once the first has exited.
    struct Two {
        var world = EngineWorld()
        var engine: Engine
        var applied = 0
        let root: ProcessKey
        let child: ProcessKey

        init(startsAreExact: Bool = true) {
            engine = Engine.fixture(startsAreExact: startsAreExact)
            world.isExact = startsAreExact
            root = world.start(700, .agent)
            child = world.start(701, .agent, parent: root)
            engine.run(world, from: &applied)
        }

        var end: AgentSession.End? {
            engine.session(root)?.end
        }

        /// A second passes and a process exits. Gives the moment.
        @discardableResult
        mutating func exit(_ key: ProcessKey) -> Date {
            world.tick()
            world.exit(key)
            engine.run(world, from: &applied)
            return world.time
        }

        mutating func gap() throws -> ObservationGap {
            try SessionEngineGapTests.gap(&engine, &world, 30)
        }

        /// Its final record, for a resync.
        func final(_ key: ProcessKey) throws -> ProcessEvent {
            try .exited(#require(world.records[key]))
        }
    }

    @Test func `its root's own exit after the gap is the exact end`() throws {
        var two = Two()
        _ = try two.gap()
        two.exit(two.child)
        let left = two.exit(two.root)
        #expect(two.end == AgentSession.End(lastSeen: left, foundGone: left, isExact: true))
    }

    @Test func `the exit of another after the gap ends a window that begins with its root's exit`() throws {
        var two = Two()
        _ = try two.gap()
        let rootLeft = two.exit(two.root)
        let childLeft = two.exit(two.child)
        #expect(two.end == AgentSession.End(lastSeen: rootLeft, foundGone: childLeft, isExact: false))
    }

    @Test func `where its root left before the gap, the window begins with the gap`() throws {
        var two = Two()
        two.exit(two.root)
        two.world.tick()
        let gap = try two.gap()
        let childLeft = two.exit(two.child)
        #expect(two.end == AgentSession.End(
            lastSeen: gap.from, foundGone: childLeft, isExact: false, isInsideGap: true
        ))
    }

    @Test func `where its root left between two gaps, the window begins with its root's exit`() throws {
        var two = Two()
        _ = try two.gap()
        let rootLeft = two.exit(two.root)
        two.world.tick()
        _ = try two.gap()
        let childLeft = two.exit(two.child)
        #expect(two.end == AgentSession.End(
            lastSeen: rootLeft, foundGone: childLeft, isExact: false, isInsideGap: true
        ))
    }

    @Test func `a session that began after the gap ends exactly, whichever of its processes leaves last`() throws {
        var two = Two()
        _ = try two.gap()
        two.world.tick()
        let root = two.world.start(710, .agent)
        let child = two.world.start(711, .agent, parent: root)
        two.exit(root)
        let left = two.exit(child)
        #expect(two.engine.session(root)?.gaps == AgentSession.Gaps())
        #expect(two.engine.session(root)?.end == AgentSession.End(lastSeen: left, foundGone: left, isExact: true))
    }

    /// Another process may have held the session open after its root, for as long as nothing was observed.
    @Test(arguments: [0.0, 3.0])
    func `its root's exit inside the lost span ends a window that lasts as long as the span`(more: Double) throws {
        var two = Two()
        two.exit(two.child)
        let given = two.world.time
        two.world.tick()
        two.world.exit(two.root)
        let left = two.world.time
        two.world.tick(more)
        try SessionEngineResyncTests.resync(
            &two.engine, &two.world, since: given, restating: [two.final(two.root)]
        )
        // At the very end of the span nothing can have come after it.
        #expect(two.end == AgentSession.End(
            lastSeen: left, foundGone: two.world.time, isExact: more == 0, isInsideGap: more > 0
        ))
    }

    /// The root exits in the first of two lost spans, one right after the other. As the second begins, what the engine
    /// holds is as of before the first, so that the root still runs there says nothing.
    @Test(arguments: [true, false])
    func `a gap that comes before the last one was made good says nothing of the root`(byASecondOpening: Bool) throws {
        var two = Two()
        let given = two.world.time
        two.world.tick()
        two.world.exit(two.root)
        let rootLeft = two.world.time
        two.world.tick()
        let first = try #require(ObservationGap(from: given, to: two.world.time, reason: .subscriberFellBehind))
        two.engine.apply(.gap(first))
        two.world.tick()
        let shown = try ProcessEvent.appeared(#require(two.world.records[two.child]))
        if byASecondOpening {
            two.engine.beginOpening(after: .sourceFailed)
            two.engine.apply(shown)
            two.engine.apply(.resynchronized)
        } else {
            try SessionEngineResyncTests.resync(
                &two.engine, &two.world, since: first.to, restating: [two.final(two.root), shown]
            )
        }
        two.applied = two.world.events.count
        let childLeft = two.exit(two.child)
        // An opening has no final record, so it says nothing of when the root left.
        #expect(two.end == AgentSession.End(
            lastSeen: byASecondOpening ? given : rootLeft, foundGone: childLeft, isExact: false, isInsideGap: true
        ))
    }

    /// The agent exits, and at that very moment its shell runs the agent, so that the session goes on. The subscriber
    /// is given the exit and loses the rest of the moment.
    @Test func `a gap that cuts a moment comes too late for an end found at it`() throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let root = world.start(700, .agent)
        let shell = world.start(701, .shell, parent: root)
        engine.run(world, from: &applied)
        world.tick()
        world.exit(root)
        engine.apply(world.events[applied])
        let given = world.time
        world.exec(shell, .agent)
        world.tick()
        try SessionEngineResyncTests.resync(
            &engine, &world, since: given, restating: [.appeared(#require(world.records[shell]))]
        )
        withKnownIssue("The session had ended before the gap could count against it.") {
            #expect(engine.session(root)?.end?.isExact != true)
        }
    }

    @Test func `looking at intervals, the window begins with the gap too, not with the last sighting`() throws {
        var two = Two(startsAreExact: false)
        two.exit(two.root)
        let gap = try two.gap()
        two.world.tick()
        two.world.chdir(two.child, "/Users/example/dev/elsewhere")
        let childLeft = two.exit(two.child)
        #expect(two.end == AgentSession.End(
            lastSeen: gap.from, foundGone: childLeft, isExact: false, isInsideGap: true
        ))
    }

    /// A look can fail to read a process without saying so. The root was last seen before the gap, whatever the table
    /// held as the gap began.
    @Test func `a root found gone after the gap says how long the session is known to have gone on`() throws {
        var two = Two(startsAreExact: false)
        let rootSeen = two.world.time
        two.world.tick(5)
        _ = try two.gap()
        two.exit(two.root)
        two.world.tick()
        two.world.chdir(two.child, "/Users/example/dev/elsewhere")
        let childLeft = two.exit(two.child)
        #expect(two.end == AgentSession.End(
            lastSeen: rootSeen, foundGone: childLeft, isExact: false, isInsideGap: true
        ))
    }
}
