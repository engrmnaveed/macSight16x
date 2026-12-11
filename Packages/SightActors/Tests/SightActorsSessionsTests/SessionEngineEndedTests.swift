// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// An ended session takes no new agent process: the engine marks a session ended in its memory when the end rule says
// so, or when it names a session it never kept whose root no longer runs, and a process that would then join it by
// running its agent starts a session of its own inside it (actors-and-agents §4, "End").

@Suite("Session engine: an ended session takes no new agent process")
struct SessionEngineEndedTests {
    /// An agent starts a multiplexer's server and exits; later the person runs the agent again in the server.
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

    @Test func `a member that ran the agent and exited before the end keeps its answer after a resync`() throws {
        var world = EngineWorld()
        let root = world.start(700, .agent)
        let member = world.start(701, .agent, parent: root)
        let tool = world.start(702, .curl, parent: member)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(member)
        engine.run(world, from: &applied)
        world.tick()
        world.exit(root)
        engine.run(world, from: &applied)
        let session = engineRoot(root)
        #expect(engine.sessions[session]?.life == .ended(stillRunning: 1))
        #expect(engine.memory.hasEnded(session))

        // A resync while both exited records are still in the table: every process held is resolved again.
        let from = world.time
        world.tick()
        try engine.apply(.gap(#require(ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind))))
        var record = try #require(world.records[tool])
        record.lastSeen = world.time
        engine.apply(.appeared(record))
        engine.apply(.resynchronized)

        #expect(engine.table.process(member)?.exit != nil)
        #expect(engine.answer(for: member)?.attribution.session == session)
        #expect(engine.answer(for: tool)?.attribution.session == session)
        #expect(engine.sessions.keys.sorted(by: Engine.rootsFirst) == [session])
    }

    /// Where the new file comes in `NeverKept`: after the moment the program runs at was settled, the same with the
    /// owner settling again at once, or between the events of the moment the program exits at.
    enum FileComes: CaseIterable {
        case afterTheSettle, afterTheSettleSettledAgain, insideTheExitsMoment
    }

    /// A program the old file does not know runs with a multiplexer's server below it. A new file knows the program as
    /// an agent, and the program exits. Later the agent runs again in the server. The program's session was never
    /// kept, unless the owner settled at once: its root no longer ran when the new file first named it.
    struct NeverKept {
        var engine = Engine.fixture(registry: EngineRegistry.matcher(other: false))
        let program: ProcessKey
        let server: ProcessKey
        let again: ProcessKey
        /// Whether the program's session was marked ended once the moment of its exit was resolved, before any agent
        /// process came to it: the mark the owner passes on, so that a resolver elsewhere refuses the agent run again.
        let markedBeforeAgain: Bool

        init(file comes: FileComes) {
            var world = EngineWorld()
            program = world.start(700, .otherAgent)
            server = world.start(701, .tmux, parent: program)
            var applied = 0
            engine.run(world, from: &applied)
            let file = EngineRegistry.matcher(sequence: 2)
            if comes != .insideTheExitsMoment {
                engine.replaceRecognizer(file)
            }
            if comes == .afterTheSettleSettledAgain {
                engine.settle()
            }
            world.tick()
            world.exit(program)
            world.start(702, .curl)
            for event in world.events[applied...] {
                engine.apply(event)
                if comes == .insideTheExitsMoment, case .exited = event {
                    engine.replaceRecognizer(file)
                }
            }
            applied = world.events.count
            engine.settle()
            markedBeforeAgain = engine.memory.hasEnded(engineRoot(program, EngineRegistry.otherAgent))
            world.tick()
            again = world.start(703, .otherAgent, parent: server)
            engine.run(world, from: &applied)
        }
    }

    @Test(arguments: FileComes.allCases)
    func `an agent run again under a session the engine never kept is a session of its own inside it`(
        file comes: FileComes
    ) throws {
        let fixture = NeverKept(file: comes)
        let ended = engineRoot(fixture.program, EngineRegistry.otherAgent)

        #expect(fixture.markedBeforeAgain)
        #expect(fixture.engine.memory.hasEnded(ended))
        #expect(fixture.engine.answer(for: fixture.server)?.attribution.session == ended)
        let own = engineRoot(fixture.again, EngineRegistry.otherAgent)
        #expect(fixture.engine.answer(for: fixture.again)?.attribution.session == own)
        let session = try #require(fixture.engine.sessions[own])
        #expect(session.chain.sessions == [ended])
        #expect(session.life == .running(heldOpenBy: .root))
        // Settled at once, the new file found the program running, so its session was kept, and ended.
        #expect((fixture.engine.sessions[ended] != nil) == (comes == .afterTheSettleSettledAgain))
        #expect(fixture.engine.sessions[ended]?.counts.agentMembersRunning ?? 0 == 0)
        #expect(fixture.engine.eventsAfterSettle == 0)
    }

    @Test(arguments: [false, true])
    func `an agent whose own answer first names the session that ended unseen above it starts its own inside it`(
        withTool: Bool
    ) throws {
        // A program the old file does not know runs, with a child that runs the same program, and exits. The new file
        // knows the program as an agent: the child's own walk is the first to name the program's session, which ended
        // unseen. A tool beside the child is resolved after it, or not at all.
        var world = EngineWorld()
        let program = world.start(700, .otherAgent)
        let child = world.start(701, .otherAgent, parent: program)
        let tool = withTool ? world.start(702, .curl, parent: program) : nil
        var engine = Engine.fixture(registry: EngineRegistry.matcher(other: false))
        var applied = 0
        engine.run(world, from: &applied)
        world.tick()
        world.exit(program)
        engine.run(world, from: &applied)

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        engine.settle()

        let ended = engineRoot(program, EngineRegistry.otherAgent)
        #expect(engine.memory.hasEnded(ended))
        #expect(engine.sessions[ended] == nil)
        let own = engineRoot(child, EngineRegistry.otherAgent)
        #expect(engine.answer(for: child)?.attribution.session == own)
        let session = try #require(engine.sessions[own])
        #expect(session.chain.sessions == [ended])
        #expect(session.replaced == nil)
        if let tool {
            #expect(engine.answer(for: tool)?.attribution.session == ended)
        }
    }
}
