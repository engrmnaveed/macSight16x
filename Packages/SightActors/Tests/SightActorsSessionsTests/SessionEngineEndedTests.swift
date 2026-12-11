// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// An ended session takes no new agent process: the engine marks a session ended in its memory when the end rule says
// so,
// and a process that would then join it by running its agent starts a session of its own inside it
// (actors-and-agents §4, "End").

@Suite("Session engine: an ended session takes no new agent process")
struct SessionEngineEndedTests {
    /// The review's smallest case: an agent starts a multiplexer's server and exits; later the person runs the agent
    /// again in the server.
    struct LeftRunning {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let agent: ProcessKey
        let server: ProcessKey

        init() {
            let shell = world.start(600, .shell)
            agent = world.start(700, .agent, parent: shell)
            server = world.start(701, .tmux, parent: agent)
            world.tick()
            world.exit(agent)
            engine.run(world, from: &applied)
        }

        mutating func run() {
            engine.run(world, from: &applied)
        }
    }

    @Test func `an agent run again in a server an ended session left running is a session of its own inside it`(
    ) throws {
        var fixture = LeftRunning()
        let ended = try #require(fixture.engine.session(fixture.agent))
        #expect(ended.life == .ended(stillRunning: 1))
        #expect(fixture.engine.memory.hasEnded(engineRoot(fixture.agent)))

        fixture.world.tick()
        let again = fixture.world.start(702, .agent, parent: fixture.server)
        fixture.run()

        let session = try #require(fixture.engine.session(again))
        #expect(session.chain.sessions == [engineRoot(fixture.agent)])
        #expect(session.bounds == [engineRoot(fixture.agent)])
        #expect(session.boundsAreKnown)
        #expect(session.firstSeenIsStart)
        #expect(session.life == .running(heldOpenBy: .root))
        let old = try #require(fixture.engine.session(fixture.agent))
        #expect(old.life == .ended(stillRunning: 1))
        #expect(old.counts.agentMembersRunning == 0)
        #expect(old.end == ended.end)
    }

    @Test func `a member left running that runs the agent in its place is a session of its own inside the ended one`(
    ) throws {
        var fixture = LeftRunning()
        fixture.world.tick()
        fixture.world.exec(fixture.server, .agent)
        fixture.run()

        let session = try #require(fixture.engine.session(fixture.server))
        #expect(session.chain.sessions == [engineRoot(fixture.agent)])
        #expect(session.replaced == engineRoot(fixture.agent))
        #expect(session.boundsAreKnown)
        let old = try #require(fixture.engine.session(fixture.agent))
        #expect(old.life == .ended(stillRunning: 0))
        #expect(old.counts == AgentSession.Counts(membersRunning: 0, agentMembersRunning: 0, joined: 1))
    }

    @Test func `a tool run in the server stays in the ended session as still running after it`() throws {
        var fixture = LeftRunning()
        fixture.world.tick()
        let tool = fixture.world.start(702, .curl, parent: fixture.server)
        fixture.run()

        #expect(fixture.engine.answer(for: tool)?.attribution.session == engineRoot(fixture.agent))
        let old = try #require(fixture.engine.session(fixture.agent))
        #expect(old.life == .ended(stillRunning: 2))
        #expect(fixture.engine.sessions.count == 1)
    }

    @Test func `an agent that starts in the server at the moment the root exits holds the session open`() throws {
        // Within one moment nothing has ended yet: the engine marks a session ended only once the moment is resolved.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let server = world.start(701, .tmux, parent: agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(agent)
        let again = world.start(702, .agent, parent: server)
        engine.run(world, from: &applied)

        let session = try #require(engine.session(agent))
        #expect(session.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(engine.answer(for: again)?.attribution.session == engineRoot(agent))
        #expect(!engine.memory.hasEnded(engineRoot(agent)))
    }

    @Test func `after the end, no member of the engine's sessions that runs the agent is running`() {
        // Every way in: a new process, a member's own exec, and a new process first seen after its exec.
        var fixture = LeftRunning()
        fixture.world.tick()
        fixture.world.start(702, .agent, parent: fixture.server)
        let shell = fixture.world.start(703, .shell, parent: fixture.server)
        fixture.world.tick()
        fixture.world.exec(shell, .agent)
        fixture.world.exec(fixture.server, .agent)
        fixture.run()

        for session in fixture.engine.sessions.values where session.life.isEnded {
            #expect(session.counts.agentMembersRunning == 0)
        }
        #expect(fixture.engine.sessions.count == 4)
    }
}
