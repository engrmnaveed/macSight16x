// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// When a session's first sighting is its start (actors-and-agents §4, "Start"). A root whose signature is read late
/// ran the agent before anyone could know it, so the moment of the reading is when its session was found, not when it
/// began.
@Suite("Session engine: when a session began", .hangCeiling)
struct SessionEngineStartTests {
    /// What one process ran, a program a moment, and when its session was first found.
    struct Beginning {
        var name: String
        var ran: [EngineProgram]
        var foundAt: Int
        var isStart: Bool
        var agentPath = false
    }

    @Test(arguments: [
        Beginning(name: "the agent", ran: [.agent], foundAt: 0, isStart: true),
        Beginning(name: "a shell runs the agent", ran: [.shell, .agent], foundAt: 1, isStart: true),
        Beginning(name: "a shell not read yet runs it", ran: [.shell.unread, .agent], foundAt: 1, isStart: true),
        Beginning(name: "the agent, read late", ran: [.agent.unread, .agent], foundAt: 1, isStart: false),
        Beginning(
            name: "a shell runs the agent, read late", ran: [.shell, .agent.unread, .agent], foundAt: 2, isStart: false
        ),
        // Whether it ran the agent all along or began to now is not known.
        Beginning(name: "nothing was known of it", ran: [.unreadable, .agent], foundAt: 1, isStart: false),
        // Known by its path before its signature is read, it was found when it began.
        Beginning(
            name: "a shell runs the agent, known by its path", ran: [.shell, .agent.unread, .agent], foundAt: 1,
            isStart: true, agentPath: true
        ),
    ])
    func `a session's start is exact only when its root was seen to begin running the agent`(row: Beginning) throws {
        var world = EngineWorld()
        var engine = Engine.fixture(registry: EngineRegistry.matcher(agentPath: row.agentPath))
        var applied = 0
        let key = world.start(700, row.ran[0])
        engine.run(world, from: &applied)
        for program in row.ran.dropFirst() {
            world.tick()
            world.exec(key, program)
            engine.run(world, from: &applied)
        }
        #expect(engine.sessions.count == 1, "\(row.name)")
        let session = try #require(engine.sessions.values.first { $0.root.process == key }, "\(row.name)")
        #expect(session.firstSeen == EngineWorld.base.addingTimeInterval(TimeInterval(row.foundAt)), "\(row.name)")
        #expect(session.firstSeenIsStart == row.isStart, "\(row.name)")
    }

    enum Admission: CaseIterable {
        case root, member, change, exit
    }

    @Test(arguments: Admission.allCases, [true, false])
    func `admission after a wait counts only what happened at that moment`(row: Admission, exact: Bool) throws {
        var world = EngineWorld()
        world.isExact = exact
        var engine = Engine.fixture(startsAreExact: exact)
        let parent = row == .member ? world.start(700, .agent) : nil
        var applied = 0
        engine.run(world, from: &applied)
        let program: EngineProgram = switch row {
        case .root, .exit: .agent
        case .member: .curl
        case .change: .shell
        }
        let key = world.start(701, program, parent: parent)
        var record = try #require(world.records[key])
        world.tick()
        record.lastSeen = world.time
        world.records[key] = record
        world.events[applied] = .appeared(record)
        switch row {
        case .root, .member: break
        case .change: world.exec(key, .agent)
        case .exit: world.exit(key)
        }
        engine.run(world, from: &applied)

        let session = try #require(engine.session(parent ?? key))
        #expect(engine.answer(for: key)?.attribution.session == session.root)
        #expect(session.firstSeen == (row == .member ? EngineWorld.base : world.time))
        #expect(session.firstSeenIsStart == (exact && (row == .member || row == .change)))
        #expect(session.end?.foundGone == (row == .exit ? world.time : nil))
        let activity: Date? = switch row {
        case .root: nil
        case .member: EngineWorld.base
        case .change, .exit: world.time
        }
        #expect(session.activity.latest(.process) == .known(activity))
    }

    @Test func `a signature read at the moment the agent started leaves its start exact`() throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let key = world.start(700, .agent.unread)
        world.exec(key, .agent)
        engine.run(world, from: &applied)
        let session = try #require(engine.session(key))
        #expect(session.firstSeen == world.time && session.firstSeenIsStart)
    }

    /// The same through the service, for a program a registry file lists and one the person said is an agent.
    @Test(arguments: [true, false])
    func `the service gives no exact start at a late reading`(byTheAnswer: Bool) async {
        var harness = await AnsweredHarness(
            ScriptedAnswers(byTheAnswer ? [ToldFixture.helper: .agent] : [:]),
            registry: ToldFixture.matcher(byTheAnswer ? .nothing : .agent)
        )
        await harness.settle([.resynchronized])
        let early = harness.world.start(700, .helper)
        let late = harness.world.start(701, EngineProgram.helper.unread)
        await harness.settle()
        harness.world.tick()
        harness.world.exec(late, .helper)
        await harness.settle()
        #expect(await harness.session(early)?.firstSeenIsStart == true)
        #expect(await harness.session(late)?.firstSeen == harness.world.time)
        #expect(await harness.session(late)?.firstSeenIsStart == false)
        await harness.sessions.service.stop()
    }
}
