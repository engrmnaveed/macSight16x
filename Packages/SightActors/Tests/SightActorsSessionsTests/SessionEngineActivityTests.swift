// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What moves a session's latest activity of the process kind (actors-and-agents §4, "Idle"). A process does something
/// when it starts, runs another program in its place or exits. When something of it is only read, it did nothing then.
@Suite("Session engine: what is activity", .hangCeiling)
struct SessionEngineActivityTests {
    /// What a process of a session ran, and what it was seen as ten minutes later.
    struct Later {
        var name: String
        var ran: EngineProgram
        var seenAs: EngineProgram
        var isActivity: Bool
        /// The session's root itself, known by its path until its signature is read, and not a process below it.
        var isRoot = false
    }

    @Test(arguments: [
        Later(name: "a tool runs a shell", ran: .node, seenAs: .shell, isActivity: true),
        Later(name: "a tool not read yet runs a shell", ran: .node.unread, seenAs: .shell, isActivity: true),
        Later(name: "a tool is read late", ran: .node.unread, seenAs: .node, isActivity: false),
        Later(name: "a child of the agent is read late", ran: .agent.unread, seenAs: .agent, isActivity: false),
        Later(name: "the root is read late", ran: .agent.unread, seenAs: .agent, isActivity: false, isRoot: true),
        // Whether it ran the tool all along or began to now is not known.
        Later(name: "nothing was known of it", ran: .unreadable, seenAs: .node, isActivity: false),
    ])
    func `a session is active when a process does something, not when it is read`(row: Later) throws {
        var world = EngineWorld()
        var engine = Engine.fixture(registry: EngineRegistry.matcher(agentPath: row.isRoot))
        var applied = 0
        let root = world.start(700, row.isRoot ? row.ran : .agent)
        let child = world.start(701, row.isRoot ? .shell : row.ran, parent: root)
        engine.run(world, from: &applied)
        let began = world.time
        world.tick(600)
        world.exec(row.isRoot ? root : child, row.seenAs)
        engine.run(world, from: &applied)
        let session = try #require(engine.sessions.values.first { $0.root.process == root }, "\(row.name)")
        #expect(session.activity.latest(.process) == .known(row.isActivity ? world.time : began), "\(row.name)")
    }

    @Test func `a process read at the moment it started was active then`() throws {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var applied = 0
        let root = world.start(700, .agent)
        engine.run(world, from: &applied)
        world.tick(600)
        let child = world.start(701, EngineProgram.node.unread, parent: root)
        world.exec(child, .node)
        engine.run(world, from: &applied)
        #expect(try #require(engine.session(root)).activity.latest(.process) == .known(world.time))
    }

    /// The same through the service, for a program a registry file lists and one the person said is an agent. A session
    /// found at the reading was not seen to do anything yet.
    @Test(arguments: [true, false])
    func `the service takes no late reading for activity`(byTheAnswer: Bool) async {
        var harness = await AnsweredHarness(
            ScriptedAnswers(byTheAnswer ? [ToldFixture.helper: .agent] : [:]),
            registry: ToldFixture.matcher(byTheAnswer ? .nothing : .agent)
        )
        await harness.settle([.resynchronized])
        let root = harness.world.start(700, .helper)
        let tool = harness.world.start(701, EngineProgram.node.unread, parent: root)
        let late = harness.world.start(702, EngineProgram.helper.unread)
        await harness.settle()
        let began = harness.world.time
        harness.world.tick(600)
        harness.world.exec(tool, .node)
        harness.world.exec(late, .helper)
        await harness.settle()
        #expect(await harness.session(root)?.activity.latest(.process) == .known(began))
        #expect(await harness.session(late)?.activity.latest(.process) == .known(nil))

        harness.world.tick()
        harness.world.exec(tool, .shell)
        await harness.settle()
        #expect(await harness.session(root)?.activity.latest(.process) == .known(harness.world.time))
        await harness.sessions.service.stop()
    }
}
