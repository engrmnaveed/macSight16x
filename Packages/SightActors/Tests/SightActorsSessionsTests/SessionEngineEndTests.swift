// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Where a session's end comes from: the last process to hold it open, at the moment that process left, and never one
/// that left earlier while another held it open (actors-and-agents §4, "End"). In each stream the agent exits a second
/// after its opening, and its child, the same agent, holds the session open until it leaves in the way the test names.
@Suite("Session engine: where an end comes from")
struct SessionEngineEndTests {
    /// The session, its child still holding it open, and the time the child was last seen before it leaves.
    struct HeldByChild {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let root: ProcessKey
        let child: ProcessKey
        let sighted: Date

        init(limits: SessionEngineLimits = SessionEngineLimits()) {
            engine = Engine.fixture(limits: limits)
            root = world.start(700, .agent)
            child = world.start(701, .agent, parent: root)
            sighted = world.time
            world.tick()
            world.exit(root)
            engine.run(world, from: &applied)
            world.tick()
        }

        var session: AgentSession? {
            engine.session(root)
        }

        mutating func run() {
            engine.run(world, from: &applied)
        }

        /// The child's record as its exit gives it, with a program the stream never reported before.
        mutating func finalRecord(running program: EngineProgram) throws -> ObservedProcess {
            var record = try #require(world.records[child])
            record.executablePath = program.path
            record.signing = program.signing
            record.exit = ProcessExit(time: world.time, isExact: true)
            record.lastSeen = world.time
            world.records[child] = record
            return record
        }
    }

    @Test func `the session goes on while its child holds it open`() {
        let held = HeldByChild()
        #expect(held.session?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(held.session?.end == nil)
    }

    @Test func `a child that runs a shell in its place and exits, both at one moment, ends the session then`() {
        var held = HeldByChild()
        held.world.exec(held.child, .shell)
        held.world.exit(held.child)
        held.run()
        let time = held.world.time
        #expect(held.session?.end == AgentSession.End(lastSeen: time, foundGone: time, isExact: true))
    }

    @Test func `a child whose final record gives another program left some time since it was last seen`() throws {
        var held = HeldByChild()
        let last = try held.finalRecord(running: .shell)
        held.engine.apply(.exited(last))
        held.engine.settle()
        #expect(held.session?.end == AgentSession.End(
            lastSeen: held.sighted, foundGone: held.world.time, isExact: false
        ))
    }

    @Test func `a child a resync ends with another program left inside the gap, by its exit`() throws {
        var held = HeldByChild()
        let from = held.world.time
        held.world.tick()
        let last = try held.finalRecord(running: .shell)
        held.world.tick()
        try SessionEngineResyncTests.resync(&held.engine, &held.world, since: from, restating: [.exited(last)])
        #expect(held.session?.end == AgentSession.End(
            lastSeen: held.sighted, foundGone: last.lastSeen, isExact: false, isInsideGap: true
        ))
    }

    @Test func `a child that exits at the moment a file without its agent comes ends the session then`() {
        var held = HeldByChild()
        held.world.start(702, .shell)
        held.world.exit(held.child)
        for event in held.world.events[held.applied...] {
            held.engine.apply(event)
            held.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2, agent: false))
        }
        held.engine.settle()
        let time = held.world.time
        #expect(held.session?.end == AgentSession.End(lastSeen: time, foundGone: time, isExact: true))
    }

    /// The child neither exits nor runs another program: the file alone ends the session. Whatever event comes next,
    /// one about the child too, no process was seen to leave at that moment.
    @Test(arguments: [true, false])
    func `a file without its agent ends the session, and no moment is the exact end`(childIsSeenAgain: Bool) {
        var held = HeldByChild()
        held.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2, agent: false))
        if childIsSeenAgain {
            held.world.chdir(held.child, "/Users/example/dev/elsewhere")
        } else {
            held.world.start(702, .shell)
        }
        held.run()
        let time = held.world.time
        #expect(held.session?.life == .ended(stillRunning: 1))
        #expect(held.session?.end == AgentSession.End(lastSeen: time, foundGone: time, isExact: false))
    }

    /// A program at the agent's path passes for the agent until its signature is read. The reading is no change of
    /// program, so nothing left then either. A shell run in its place is one.
    @Test(arguments: [(EngineProgram.atTheAgentsPath, false), (.shell, true)])
    func `a child whose signature is read late, and is another's, did not leave when it was read`(
        program: EngineProgram, isExact: Bool
    ) {
        var world = EngineWorld()
        var engine = Engine.fixture(registry: EngineRegistry.matcher(agentPath: true))
        var applied = 0
        let root = world.start(700, .agent)
        let child = world.start(701, EngineProgram.atTheAgentsPath.unread, parent: root)
        world.tick()
        world.exit(root)
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))

        world.tick()
        world.exec(child, program)
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: world.time, foundGone: world.time, isExact: isExact
        ))
    }

    @Test func `a root brought back after its exit, against the contract, ends unknown, and it says so`() throws {
        // The contract allows nothing about a process after its exit. A table that let go of the exit cannot tell, and
        // the engine has forgotten that the process was the root when it goes for good.
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var world = EngineWorld()
        var engine = Engine.fixture(limits: limits)
        var applied = 0
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        let shell = world.start(702, .shell)
        var running = try #require(world.records[root])
        let first = world.time
        engine.run(world, from: &applied)
        world.tick()
        world.exit(child)
        engine.run(world, from: &applied)
        world.tick()
        world.exit(root)
        world.exit(shell)
        running.lastSeen = world.time
        world.records[root] = running
        world.events.append(.appeared(running))
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.life == .running(heldOpenBy: .root))

        world.tick()
        world.exit(root)
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.end == AgentSession.End(
            lastSeen: first, foundGone: world.time, isExact: false
        ))
    }
}
