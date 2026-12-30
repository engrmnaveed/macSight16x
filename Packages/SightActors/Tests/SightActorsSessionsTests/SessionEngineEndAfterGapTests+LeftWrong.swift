// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The ends that the rule leaves exact and wrong because a gap hid which session a process is in: the shortest stream
/// of each kind, as a known issue (actors-and-agents §4, "An end after a gap"). A gap that cuts a moment is one more,
/// in the suite's own file.
extension SessionEngineEndAfterGapTests {
    /// One world and two engines: one that loses some of it and is given a resync, and one that is told everything.
    struct Told {
        var world = EngineWorld()
        var given = Engine.fixture()
        var whole = Engine.fixture()
        private var next = 0
        private var latest = EngineWorld.base

        /// Both are told what the world did since.
        mutating func tell() {
            for event in world.events[next...] {
                given.apply(event)
                whole.apply(event)
            }
            given.settle()
            whole.settle()
            next = world.events.count
            latest = world.time
        }

        /// One is told what the world did since. The other gets a gap and these processes as they stand.
        mutating func lose(restating shown: [ProcessKey]) throws {
            whole.run(world, from: &next)
            let restated = try shown.map { try ProcessEvent.appeared(#require(world.records[$0])) }
            try SessionEngineResyncTests.resync(&given, &world, since: latest, restating: restated)
            world.tick()
        }
    }

    /// The agent's shell starts the agent again inside the gap, and exits there. The resync shows the second agent
    /// process with nothing above it, so it gets a session of its own.
    @Test func `an end is too early without a process that began inside the gap, its starter gone`() throws {
        var told = Told()
        let root = told.world.start(700, .agent)
        told.tell()
        told.world.tick()
        let shell = told.world.start(701, .shell, parent: root)
        let child = told.world.start(702, .agent, parent: shell)
        told.world.tick()
        told.world.exit(shell)
        try told.lose(restating: [root, child])
        told.world.exit(root)
        told.tell()

        #expect(told.whole.session(root)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        withKnownIssue("The resync shows nothing between the process and the session it began in.") {
            #expect(told.given.session(root)?.end?.isExact != true)
        }
    }

    /// The same, but that the second agent process is told of only after the gap, as when a provider held it back.
    @Test func `an end is too early without a process told of after the gap, its starter gone`() throws {
        var told = Told()
        let root = told.world.start(700, .agent)
        told.tell()
        told.world.tick()
        let shell = told.world.start(701, .shell, parent: root)
        told.world.tick()
        told.world.exit(shell)
        try told.lose(restating: [root])
        told.world.start(702, .agent, parent: shell)
        told.world.tick()
        told.world.exit(root)
        told.tell()

        #expect(told.whole.session(root)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        withKnownIssue("The process names a starter that nobody was told of.") {
            #expect(told.given.session(root)?.end?.isExact != true)
        }
    }

    /// Nothing begins inside this gap. A shell was there before the one above it ran the agent, so it was in no
    /// session. Inside the gap it runs the agent too, which brings it into that session, and then the one above runs
    /// another agent in its place. The resync shows it below the other agent, so it gets a session of its own.
    @Test func `an end is too early without a process that was there before the gap and joined inside it`() throws {
        var told = Told()
        let root = told.world.start(700, .shell)
        let below = told.world.start(701, .shell, parent: root)
        told.world.tick()
        told.world.exec(root, .agent)
        told.tell()
        told.world.tick()
        told.world.exec(below, .agent)
        told.world.tick()
        told.world.exec(root, .otherAgent)
        try told.lose(restating: [root, below])
        told.world.exit(root)
        told.tell()

        #expect(told.whole.session(root)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        withKnownIssue("The resync does not show that the process joined before the one above ran another agent.") {
            #expect(told.given.session(root)?.end?.isExact != true)
        }
    }

    /// Inside the gap a shell runs one agent, starts another shell and runs a shell again, so nobody knows of that
    /// session, which the second shell is in. After the gap the first runs another agent, and so does the second: a
    /// session of its own, but it is taken into the first one's and holds it open. No gap counts against that session.
    @Test func `an end is too late with a process of a session that came and went inside the gap`() throws {
        var told = Told()
        let root = told.world.start(700, .shell)
        told.tell()
        told.world.tick()
        told.world.exec(root, .agent)
        let below = told.world.start(701, .shell, parent: root)
        told.world.tick()
        told.world.exec(root, .shell)
        try told.lose(restating: [root, below])
        told.world.exec(root, .otherAgent)
        told.world.tick()
        told.world.exec(below, .otherAgent)
        told.world.tick()
        told.world.exit(root)
        let ended = told.world.time
        told.world.tick()
        told.world.exit(below)
        told.tell()

        let agent = EngineRegistry.otherAgent
        #expect(told.whole.session(root, agent)?.end == AgentSession.End(
            lastSeen: ended, foundGone: ended, isExact: true
        ))
        #expect(told.given.session(root, agent)?.gaps == AgentSession.Gaps())
        withKnownIssue("Nobody was told of the session that the process is in.") {
            #expect(told.given.session(root, agent)?.end == told.whole.session(root, agent)?.end)
        }
    }
}
