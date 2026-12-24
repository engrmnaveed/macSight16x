// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// What the engine does with the resolver and its memory: the order it resolves in, when the memory is made, told of a
// change of file and forgotten from, and how doubt reaches a consumer.

@Suite("Session engine: resolver and memory")
struct SessionEngineMemoryTests {
    @Test func `a member that left for another agent's session and runs its first agent again is inside both`() {
        // M2-04's leftover resolver test, through the engine.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let member = world.start(701, .shell, parent: agent)
        world.tick()
        world.exec(member, .otherAgent)
        world.tick()
        let child = world.start(702, .curl, parent: member)
        world.tick()
        world.exec(member, .agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let first = engineRoot(agent)
        let away = engineRoot(member, EngineRegistry.otherAgent)
        let back = engineRoot(member)
        #expect(Set(engine.sessions.keys) == [first, away, back])
        #expect(engine.sessions[back]?.chain.sessions == [first, away])
        #expect(engine.answer(for: child)?.attribution.session == away)
        #expect(engine.sessions[away]?.counts.membersRunning == 1)
        #expect(engine.sessions[first]?.counts.membersRunning == 0)
    }

    @Test(arguments: [false, true])
    func `a cut walk whose top is its only remembered process rests on it`(topRunsAnotherAgent: Bool) {
        // M2-04's other leftover test, through the engine: 40 shells below an agent appear at one moment, so every
        // walk past the 32nd link rests on a process above it that the engine resolved first.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        world.tick()
        var chain: [ProcessKey] = []
        for depth in 1 ... 40 {
            let program: EngineProgram = depth == 8 && topRunsAnotherAgent ? .otherAgent : .shell
            chain.append(world.start(Int32(1000 + depth), program, parent: chain.last ?? agent))
        }
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let session = topRunsAnotherAgent ? engineRoot(chain[7], EngineRegistry.otherAgent) : engineRoot(agent)
        let leaf = engine.answer(for: chain[39])?.attribution
        #expect(leaf?.walkEnd == .depthLimitAnchored)
        #expect(leaf?.session == session)
        #expect(engine.sessions.count == (topRunsAnotherAgent ? 2 : 1))
    }

    @Test func `a 33-deep chain at one moment, its events in any order, is one session`() {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        var applied = 0
        var engine = Engine.fixture()
        engine.run(world, from: &applied)
        world.tick()
        var parent = agent
        for depth in 1 ... 33 {
            parent = world.start(Int32(1000 + depth), .shell, parent: parent)
        }
        let leaf = world.start(2000, .shell, parent: parent)
        world.exec(leaf, .agent)
        // Deepest first, as a provider with exact times may send them; each process's own events stay in order.
        let moment = Array(world.events[applied...])
        for event in moment.suffix(2) + moment.dropLast(2).reversed() {
            engine.apply(event)
        }
        engine.settle()

        #expect(engine.sessions.count == 1)
        #expect(engine.answer(for: leaf)?.attribution.session == engineRoot(agent))

        // The same processes resolved deepest first, as the events came, would count a second session.
        var memory = AttributionMemory(began: EngineWorld.began)
        var table = ProcessTableState()
        world.events.forEach { table.apply($0) }
        let resolver = LineageResolver(recognizer: EngineRegistry.matcher())
        _ = resolver.resolve(agent, in: table, memory: &memory)
        #expect(resolver.resolve(leaf, in: table, memory: &memory).session == engineRoot(leaf))
    }

    @Test(arguments: [true, false])
    func `a late child of a process past its time gets the same answer whatever the order of its moment`(
        childFirst: Bool
    ) throws {
        // Through the engine: a shell in the agent's session exits at 1; at 62, past its minute, a child it started
        // before its exit is first reported, beside another process.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let shell = world.start(701, .shell, parent: agent)
        world.tick()
        world.exit(shell)
        world.tick(61)
        let late = world.start(702, .curl, parent: shell)
        world.start(703, .curl)
        var engine = Engine.fixture()
        let before = world.events.count - 2
        for event in world.events[..<before] {
            engine.apply(event)
        }
        let moment = Array(world.events[before...])
        for event in childFirst ? moment : moment.reversed() {
            engine.apply(event)
        }
        engine.settle()

        // The table let the shell go when the moment began, before either event; the memory still held its session.
        #expect(engine.table.process(shell) == nil)
        let answer = try #require(engine.answer(for: late)?.attribution)
        #expect(answer.session == engineRoot(agent))
        #expect(answer.link == .remembered)
        #expect(engine.memory.session(of: shell) == nil)
    }

    @Test func `the engine's memory holds twice every process the stream can ask about, and reserves as it fills`() {
        let engine = Engine.fixture()

        #expect(engine.memory.capacity == 2 * (ProviderStream.openRecordLimit + ProcessTableState.defaultExitedLimit))
        #expect(engine.memory.capacity == 24572)
        #expect(engine.memory.reservation == .asNeeded)
        // A table that keeps other exits moves it.
        var limits = SessionEngineLimits()
        limits.exitedLimit = 100
        #expect(Engine.fixture(limits: limits).memory.capacity == 2 * (ProviderStream.openRecordLimit + 100))
    }

    @Test func `a session whose root started before the memory began reads possibly incomplete`() throws {
        var world = EngineWorld()
        let before = world.start(700, .agent)
        let after = world.start(800, .agent, startedAt: 9_000_000_000)
        let began = Date(timeIntervalSince1970: Double(EngineWorld.boot + 5_000_000_000) / 1_000_000)
        var engine = Engine.fixture(began: began, opened: false)
        for event in world.events {
            engine.apply(event)
        }
        engine.apply(.resynchronized)

        #expect(try #require(engine.session(before)).chain.isComplete == false)
        #expect(try #require(engine.session(after)).chain.isComplete)
        #expect(engine.session(before)?.boundsAreKnown == false)
    }

    @Test func `a registry change keeps the memory and is resolved again; the same file changes nothing`() {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let child = world.start(701, .curl, parent: agent)
        let other = world.start(702, .otherAgent, parent: agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        engine.replaceRecognizer(EngineRegistry.matcher())
        #expect(engine.memory.registryChanges == 0)

        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2, other: false))
        engine.settle()

        #expect(engine.memory.registryChanges == 1)
        #expect(engine.answer(for: child)?.attribution.session == engineRoot(agent))
        #expect(engine.answer(for: child)?.attribution.enclosing?.isComplete == false)
        // The other agent is not known to the new file; its process keeps the session it was remembered in, which
        // goes on while its root runs.
        #expect(engine.answer(for: other)?.attribution.session == engineRoot(other, EngineRegistry.otherAgent))
        #expect(engine.session(other, EngineRegistry.otherAgent)?.life == .running(heldOpenBy: .root))
        #expect(engine.session(agent)?.chain.isComplete == false)
        #expect(engine.session(agent)?.counts.membersRunning == 1)
    }

    @Test func `two sessions that differ only in the kind of rule stay two`() {
        var world = EngineWorld()
        // A copy of the agent at its path rule, signed by no team; then another agent in its place; then the signed
        // program, which is the agent by its signature: a session of its own, beside the one its path rule began.
        let copy = EngineProgram(path: EngineProgram.agent.path, signing: EngineProgram.pathAgent.signing)
        let process = world.start(700, copy)
        world.tick()
        world.exec(process, .otherAgent)
        world.tick()
        world.exec(process, .agent)
        var engine = Engine.fixture(registry: EngineRegistry.matcher(agentPath: true))
        var applied = 0
        engine.run(world, from: &applied)

        let byPath = engineRoot(process, rule: .executablePath)
        let bySignature = engineRoot(process)
        let other = engineRoot(process, EngineRegistry.otherAgent)
        #expect(Set(engine.sessions.keys) == [byPath, other, bySignature])
        #expect(engine.sessions[bySignature]?.chain.sessions == [byPath, other])
    }

    @Test func `a process the table lets go of is forgotten everywhere`() {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let child = world.start(701, .curl, parent: agent)
        world.tick()
        world.exit(child)
        world.tick(120)
        world.start(702, .curl, parent: agent)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.table.process(child) == nil)
        #expect(engine.memory.session(of: child) == nil)
        #expect(engine.answer(for: child) == nil)
        #expect(engine.session(agent)?.counts == AgentSession.Counts(membersRunning: 1, joined: 2))
    }

    @Test func `after the memory dropped a process, an answer of no session says it may have lost one`() throws {
        // The shell is in the agent's session. Other agents push it out of a small memory, and the agent's record
        // leaves a table that keeps one exit: the shell's child then finds no session, which may be one it lost.
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        let shell = world.start(701, .shell, parent: agent)
        world.tick()
        let others = (800 ..< 804).map { world.start(Int32($0), .otherAgent) }
        world.tick()
        world.exit(agent)
        world.tick()
        world.exit(others[0])
        world.tick()
        let lost = world.start(702, .curl, parent: shell)
        var engine = Engine.fixture(limits: { var limits = SessionEngineLimits()
            limits.memoryCapacity = 3
            limits.exitedLimit = 1
            return limits
        }())
        var applied = 0
        engine.run(world, from: &applied)

        #expect(engine.memory.evictions > 0)
        let answer = try #require(engine.answer(for: lost))
        #expect(answer.attribution.session == nil)
        #expect(answer.mayHaveLostSession)
        #expect(engine.answer(for: EngineWorld.launchd) == nil)
        #expect(engine.sessions.values.allSatisfy { engine.answer(for: $0.root.process)?.mayHaveLostSession != true })
    }

    @Test(arguments: [false, true])
    func `a path-rule agent inside a signature session is bounded by it`(inPlace: Bool) throws {
        var world = EngineWorld()
        let agent = world.start(700, .agent)
        world.tick()
        let pathRoot: ProcessKey
        if inPlace {
            world.exec(agent, .pathAgent)
            pathRoot = agent
        } else {
            pathRoot = world.start(701, .pathAgent, parent: agent)
        }
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let session = try #require(engine.session(pathRoot, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(session.bounds == [engineRoot(agent)])
        #expect(session.boundsAreKnown)
    }

    @Test func `a path-rule session whose chain is not known says its bounds are not known`() throws {
        var world = EngineWorld()
        let root = world.start(700, .pathAgent, unknownParent: true)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)

        let session = try #require(engine.session(root, EngineRegistry.pathAgent, rule: .executablePath))
        #expect(session.chain == .notKnown)
        #expect(!session.boundsAreKnown)
    }
}
