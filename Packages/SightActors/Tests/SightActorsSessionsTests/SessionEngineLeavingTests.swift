// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What the engine keeps of the processes that leave at one moment, and for how long: enough to tell a session's end
/// though the table let go of a final record as it took it, and nothing once the moment is over (actors-and-agents §4,
/// "End").
@Suite("Session engine: who left at a moment")
struct SessionEngineLeavingTests {
    typealias HeldByChild = SessionEngineEndTests.HeldByChild

    /// A table that keeps one exited record. Of two exits at one moment it lets go of the one with the lower pid.
    static let oneExit = {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        return limits
    }()

    @Test func `nothing of who left is kept once the moment is over`() {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let root = world.start(700, .agent)
        let others = (0 ..< 20).map {
            world.start(Int32(701 + $0), $0.isMultiple(of: 2) ? .agent : .shell, parent: root)
        }
        engine.run(world, from: &applied)
        for key in [root] + others {
            world.tick()
            world.exit(key)
            engine.apply(world.events[applied])
            applied += 1
            // The moment before is over, so this exit alone is kept.
            #expect(Array(engine.finalRecords.keys) == [key])
            #expect(engine.holderExits.isEmpty)
        }
        engine.settle()
        #expect(engine.finalRecords.isEmpty && engine.holderExits.isEmpty)
        #expect(engine.session(root)?.life == .ended(stillRunning: 0))
    }

    @Test func `a root whose exit the table lets go of as it takes it ends its session then`() {
        var world = EngineWorld()
        var engine = Engine.fixture(limits: Self.oneExit)
        var applied = 0
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        let shell = world.start(702, .shell)
        world.tick()
        world.exit(child)
        engine.run(world, from: &applied)

        world.tick()
        world.exit(shell)
        world.exit(root)
        for event in world.events[applied...] {
            engine.apply(event)
        }
        #expect(engine.table.process(root) == nil && engine.table.process(shell) != nil)
        engine.settle()
        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: world.time, foundGone: world.time, isExact: true
        ))
    }

    /// The agent's program in another place.
    static let movedAgent = EngineProgram(
        path: .known(ObservedString("/opt/example/new/example-agent")), signing: EngineProgram.agent.signing
    )

    /// The final record alone says what the child ran at its exit. If that is its agent still, as after an update that
    /// moved the program, it held the session open until then; if not, it left at some time since it was last seen.
    @Test(arguments: [(Self.movedAgent, true), (EngineProgram.shell, false)])
    func `a child whose exit the table lets go of as it takes it left as its final record says`(
        program: EngineProgram, isTheAgent: Bool
    ) throws {
        var held = HeldByChild(limits: Self.oneExit)
        let shell = held.world.start(702, .shell)
        // Seen once more, so that its last sighting is not the session's first.
        held.world.chdir(held.child, "/Users/example/dev/elsewhere")
        held.run()
        let sighted = held.world.time

        held.world.tick()
        held.world.exit(shell)
        try held.world.events.append(.exited(held.finalRecord(running: program)))
        for event in held.world.events[held.applied...] {
            held.engine.apply(event)
        }
        #expect(held.engine.table.process(held.child) == nil)
        held.engine.settle()
        let time = held.world.time
        #expect(held.session?.end == AgentSession.End(
            lastSeen: isTheAgent ? time : sighted, foundGone: time, isExact: isTheAgent
        ))
    }

    @Test func `a child a look finds running a shell left at no exact moment`() {
        var world = EngineWorld()
        world.isExact = false
        var engine = Engine.fixture(startsAreExact: false)
        var applied = 0
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        engine.run(world, from: &applied)
        world.tick(5)
        world.exit(root)
        engine.run(world, from: &applied)
        world.tick(5)
        world.exec(child, .shell)
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.end?.foundGone == world.time)
        #expect(engine.session(root)?.end?.isExact == false)
    }

    /// Two processes that held the session open left at two moments the subscriber was not given. The engine reads
    /// both at the resync, the one that started first before the other, whichever left first. Only the root is known to
    /// have held it until it left: the child may have stopped and begun again unseen.
    @Test(arguments: [true, false])
    func `of two that left at two lost moments, the end lies between the root's exit and the span's end`(
        rootLeavesFirst: Bool
    ) throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        engine.run(world, from: &applied)
        let given = world.time
        world.tick()
        world.exit(rootLeavesFirst ? root : child)
        let sooner = world.time
        world.tick()
        world.exit(rootLeavesFirst ? child : root)
        let later = world.time
        world.tick()
        try SessionEngineResyncTests.resync(&engine, &world, since: given, restating: [
            .exited(#require(world.records[root])), .exited(#require(world.records[child])),
        ])
        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: rootLeavesFirst ? sooner : later, foundGone: world.time, isExact: false, isInsideGap: true
        ))
    }

    /// The shortest streams of two lost moments in which the last process seen to leave does not give the end. The
    /// agent exits at the first, and a shell it started runs the agent: at the second, so that the session had ended
    /// and the shell's run is a session of its own, or at the first, so that it held the session open.
    enum LostMoments: CaseIterable {
        /// The resync shows the shell as if it had held the session open, until it left inside the gap.
        case theShellHeldNothingAndLeftInside
        /// The same, until it leaves long after the gap.
        case theShellHeldNothingAndLeavesAfterwards
        /// It runs a shell again at the second. The resync shows it as it was before the gap.
        case theShellHeldItAndStoppedInside
    }

    /// One whole lost moment cannot do it: what leaves and what joins at one moment is one session
    /// (actors-and-agents §4, "A resync").
    @Test(arguments: LostMoments.allCases)
    func `after two lost moments the end is a window that holds the true one`(lost: LostMoments) throws {
        var world = EngineWorld()
        var live = Engine.fixture()
        var applied = 0
        let root = world.start(700, .agent)
        let shell = world.start(701, .shell, parent: root)
        live.run(world, from: &applied)
        var given = live
        let from = world.time

        world.tick()
        world.exit(root)
        if lost == .theShellHeldItAndStoppedInside {
            world.exec(shell, .agent)
        }
        live.run(world, from: &applied)
        var ended = world.time
        world.tick()
        switch lost {
        case .theShellHeldNothingAndLeftInside:
            world.exec(shell, .agent)
            world.exit(shell)
        case .theShellHeldNothingAndLeavesAfterwards:
            world.exec(shell, .agent)
        case .theShellHeldItAndStoppedInside:
            world.exec(shell, .shell)
            ended = world.time
        }
        live.run(world, from: &applied)

        let shown = try #require(world.records[shell])
        try SessionEngineResyncTests.resync(&given, &world, since: from, restating: [
            .exited(#require(world.records[root])), shown.exit == nil ? .appeared(shown) : .exited(shown),
        ])
        if lost == .theShellHeldNothingAndLeavesAfterwards {
            world.tick()
            world.exit(shell)
            given.run(world, from: &applied)
        }
        #expect(live.session(root)?.end == AgentSession.End(lastSeen: ended, foundGone: ended, isExact: true))
        let end = try #require(given.session(root)?.end)
        #expect(!end.isExact && end.lastSeen <= ended && ended <= end.foundGone)
    }
}
