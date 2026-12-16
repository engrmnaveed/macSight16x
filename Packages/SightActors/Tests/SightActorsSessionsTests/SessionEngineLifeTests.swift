// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// When the engine starts, keeps and ends a session (actors-and-agents §4).

@Suite("Session engine: start, members and end")
struct SessionEngineLifeTests {
    /// A terminal, a shell in it, and the agent started from the shell.
    struct Terminal {
        var world = EngineWorld()
        var terminal: ProcessKey
        var shell: ProcessKey
        var agent: ProcessKey

        init() {
            terminal = world.start(500, .terminal, cwd: "/")
            shell = world.start(501, .shell, parent: terminal, cwd: "/Users/example")
            world.tick()
            agent = world.start(700, .agent, parent: shell)
        }
    }

    @Test func `a session starts at its root, with its host, project and first sighting`() throws {
        let fixture = Terminal()
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)

        let session = try #require(engine.session(fixture.agent))
        #expect(engine.sessions.count == 1)
        #expect(session.firstSeen == EngineWorld.base.addingTimeInterval(1))
        #expect(session.firstSeenIsStart)
        #expect(session.host.displayName == "Example Terminal")
        #expect(session.project.finding.folder?.name == "acme-api")
        #expect(session.projectID != nil)
        #expect(session.chain == .none && session.boundsAreKnown)
        #expect(session.agent == SessionAgentFacts(kind: .agent, surface: .cli, defaultScope: .codingAgent))
        #expect(session.life == .running(heldOpenBy: .root))
        #expect(engine.idleness(of: session.root) == .notCovered)
    }

    @Test func `it ends when its root exits and nothing else of the agent runs, with the exit's window`() throws {
        var fixture = Terminal()
        let server = fixture.world.start(701, .node, parent: fixture.agent)
        fixture.world.tick()
        fixture.world.exit(fixture.agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)

        let session = try #require(engine.session(fixture.agent))
        #expect(session.life == .ended(stillRunning: 1))
        #expect(session.end == AgentSession.End(
            lastSeen: fixture.world.time, foundGone: fixture.world.time, isExact: true
        ))
        #expect(session.counts.membersRunning == 1 && session.counts.agentMembersRunning == 0)
        #expect(engine.answer(for: server)?.attribution.session == session.root)
    }

    @Test func `a launcher that starts the agent and exits leaves the session open`() throws {
        var fixture = Terminal()
        // The agent's launcher forks a child that is seen still running the same program, then runs other work.
        let child = fixture.world.start(701, .agent, parent: fixture.agent)
        fixture.world.tick()
        fixture.world.exit(fixture.agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)

        let session = try #require(engine.session(fixture.agent))
        #expect(engine.sessions.count == 1, "a child seen between fork and exec is a member, not a second root")
        #expect(session.life == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(session.counts.agentMembersRunning == 1)

        fixture.world.tick()
        fixture.world.exec(child, .curl)
        engine.run(fixture.world, from: &applied)
        #expect(engine.session(fixture.agent)?.life == .ended(stillRunning: 1))
        // It ended when its last agent process stopped running the agent, not when the root exited.
        #expect(engine.session(fixture.agent)?.end?.foundGone == fixture.world.time)
    }

    @Test func `an inner agent that runs its parent's agent in its place is a separate session, bounded by both`(
    ) throws {
        var fixture = Terminal()
        let shell = fixture.world.start(701, .shell, parent: fixture.agent)
        fixture.world.tick()
        fixture.world.exec(shell, .otherAgent)
        fixture.world.tick()
        fixture.world.exec(shell, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)

        let outer = engineRoot(fixture.agent)
        let middle = engineRoot(shell, EngineRegistry.otherAgent)
        let inner = try #require(engine.session(shell))
        #expect(engine.sessions.count == 3)
        #expect(inner.chain.sessions == [outer, middle])
        #expect(inner.replaced == middle && inner.bounds == [outer, middle] && inner.boundsAreKnown)
        #expect(engine.session(fixture.agent)?.counts.membersRunning == 0)
        #expect(engine.sessions[middle]?.rootNowIn == inner.root)
    }

    @Test func `a root that runs another agent in its place keeps its session open, and says where it is`() {
        var fixture = Terminal()
        fixture.world.tick()
        fixture.world.exec(fixture.agent, .otherAgent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)

        let first = engineRoot(fixture.agent)
        let second = engineRoot(fixture.agent, EngineRegistry.otherAgent)
        #expect(engine.sessions[first]?.life == .running(heldOpenBy: .root))
        #expect(engine.sessions[first]?.rootNowIn == second)
        #expect(engine.sessions[second]?.replaced == first)
        #expect(engine.sessions[second]?.bounds == [first])

        // Coming back to the first agent is the same life, never a second one.
        fixture.world.tick()
        fixture.world.exec(fixture.agent, .agent)
        engine.run(fixture.world, from: &applied)
        #expect(engine.sessions.count == 2)
        #expect(engine.sessions[first]?.rootNowIn == nil)
    }

    @Test func `an ended session never goes on again, even when its agent runs under a member that outlived it`(
    ) throws {
        var fixture = Terminal()
        let tmux = fixture.world.start(701, .tmux, parent: fixture.agent)
        fixture.world.tick()
        fixture.world.exit(fixture.agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)
        let end = try #require(engine.session(fixture.agent)?.end)

        // The person runs the agent again in the server the agent left: a session of its own, inside the old one.
        fixture.world.tick()
        let again = fixture.world.start(702, .agent, parent: tmux)
        engine.run(fixture.world, from: &applied)

        let session = try #require(engine.session(fixture.agent))
        #expect(engine.answer(for: again)?.attribution.session == engineRoot(again))
        #expect(engine.session(again)?.chain.sessions == [session.root])
        #expect(session.life == .ended(stillRunning: 1))
        #expect(session.end == end)
        #expect(session.counts.agentMembersRunning == 0)
    }

    @Test func `processes are counted where their latest answer puts them`() {
        var fixture = Terminal()
        let tool = fixture.world.start(701, .shell, parent: fixture.agent)
        let leaf = fixture.world.start(702, .curl, parent: tool)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)
        #expect(engine.session(fixture.agent)?.counts == AgentSession.Counts(membersRunning: 2, joined: 2))

        // The middle process runs another agent: it leaves for a session of its own, its child stays.
        fixture.world.tick()
        fixture.world.exec(tool, .otherAgent)
        engine.run(fixture.world, from: &applied)
        #expect(engine.session(fixture.agent)?.counts.membersRunning == 1)
        #expect(engine.answer(for: leaf)?.attribution.session == engineRoot(fixture.agent))
        #expect(engine.session(tool, EngineRegistry.otherAgent)?.chain.sessions == [engineRoot(fixture.agent)])
    }

    @Test func `the opening is resolved whole at its marker, and its sessions are not taken as starts`() throws {
        let fixture = Terminal()
        var engine = Engine.fixture(opened: false)
        for event in fixture.world.events {
            engine.apply(event)
        }
        engine.settle()
        #expect(engine.isInRun && engine.sessions.isEmpty)

        engine.apply(.resynchronized)
        let session = try #require(engine.session(fixture.agent))
        #expect(!engine.isInRun)
        #expect(!session.firstSeenIsStart)
        #expect(session.activity.latest(.process) == .known(nil))
    }

    @Test func `a process is resolved when its moment ends, not before`() {
        var fixture = Terminal()
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)
        fixture.world.tick()
        let child = fixture.world.start(701, .curl, parent: fixture.agent)
        engine.apply(fixture.world.events[applied])

        #expect(engine.answer(for: child) == nil)
        fixture.world.tick()
        fixture.world.exit(child)
        engine.apply(fixture.world.events[applied + 1])
        #expect(engine.answer(for: child)?.attribution.session == engineRoot(fixture.agent))
        #expect(engine.session(fixture.agent)?.activity
            .latest(.process) == .known(EngineWorld.base.addingTimeInterval(2)))
    }

    @Test func `a resync is resolved whole at its marker, and a root it left out ended at the gap's end`() throws {
        var fixture = Terminal()
        var engine = Engine.fixture()
        var applied = 0
        engine.run(fixture.world, from: &applied)
        let lastSeen = fixture.world.time
        // The subscriber falls behind. The resync restates the terminal and the shell, reports an agent that started
        // in the lost span, and leaves the first agent out: it exited inside the gap.
        fixture.world.tick(30)
        var restated = [fixture.terminal, fixture.shell].compactMap { fixture.world.records[$0] }
        fixture.world.events.removeAll()
        fixture.world.tick(-10)
        let late = fixture.world.start(800, .agent, parent: fixture.shell)
        try restated.append(#require(fixture.world.records[late]))
        let gap = try #require(ObservationGap(
            from: lastSeen,
            to: lastSeen.addingTimeInterval(30),
            reason: .subscriberFellBehind
        ))
        engine.apply(.gap(gap))
        restated.forEach { engine.apply(.appeared($0)) }
        engine.settle()
        #expect(engine.isInRun && engine.session(late) == nil)
        #expect(engine.idleness(of: engineRoot(fixture.agent)) == nil, "idle is not asked while a gap is open")
        #expect(engine.session(fixture.agent)?.life == .running(heldOpenBy: .root))

        engine.apply(.resynchronized)

        #expect(engine.session(fixture.agent)?.end == AgentSession.End(
            lastSeen: lastSeen, foundGone: gap.to, isExact: false, isInsideGap: true
        ))
        #expect(engine.session(late)?.firstSeenIsStart == false)
        // Found at the resync: no session is known around it, and its root may have run other agents in the gap.
        #expect(engine.session(late)?.chain == SessionChain(sessions: [], leftOut: 0, isComplete: false))
        #expect(engine.session(late)?.gaps == AgentSession.Gaps(count: 1, latest: gap))
    }

    @Test func `a member that runs the agent and is seen again has not left, whatever the end finds later`() throws {
        // The agent's launcher forks a child that runs the same program and holds the session open. The child is seen
        // again in another folder, which is no leaving. Then both exit, and a table that keeps one exited record lets
        // both go before the end is worked out, so the end has no window of an exit to take.
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let child = world.start(701, .agent, parent: root)
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var engine = Engine.fixture(limits: limits)
        var applied = 0
        engine.run(world, from: &applied)

        world.tick()
        world.chdir(child, "/Users/example/dev/elsewhere")
        engine.run(world, from: &applied)
        #expect(engine.session(root)?.counts.agentMembersRunning == 1)

        world.tick()
        world.exit(root)
        world.exit(child)
        let short = world.start(702, .curl)
        world.exit(short)
        let found = world.time
        engine.run(world, from: &applied)

        #expect(engine.table.process(root) == nil && engine.table.process(child) == nil)
        let session = try #require(engine.session(root))
        #expect(session.life.isEnded)
        // Nothing left the session at any moment it was seen; it was found gone when the table let the records go.
        #expect(session.end == AgentSession.End(lastSeen: found, foundGone: found, isExact: false))
    }

    @Test func `a provider that does not see starts exactly makes no first sighting a start`() throws {
        let fixture = Terminal()
        var engine = Engine.fixture(startsAreExact: false)
        var applied = 0
        engine.run(fixture.world, from: &applied)
        #expect(try #require(engine.session(fixture.agent)).firstSeenIsStart == false)
    }
}
