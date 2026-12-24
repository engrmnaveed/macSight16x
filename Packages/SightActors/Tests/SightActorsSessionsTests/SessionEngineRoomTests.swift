// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// How much room the engine's memory needs, so that no program can push another out of it (`SessionEngineLimits.
// memoryCapacity`). An answer of no session that may have lost one costs a connection its far end (docs/engineering/
// store.md §15.9), so a program that could fill the memory could keep Sight from storing where others connect.

/// A stream in which one agent's session holds every process a stream may hold and every exited one the table keeps,
/// and all of them are replaced by as many of another agent's session at one moment.
struct ReplacedAtOnce {
    static let running = ProviderStream.openRecordLimit
    static let exited = ProcessTableState.defaultExitedLimit

    var world = EngineWorld()
    /// The agent that runs after the moment of the replacement, and the last of the programs that it started.
    private(set) var agent: ProcessKey
    private(set) var last: ProcessKey
    /// How many events come before that moment.
    private(set) var eventsBefore = 0
    private var pid: Int32 = 1000

    init() {
        agent = world.start(700, .agent)
        last = agent
        // Those that will have exited run first, since a stream holds no more than its limit running.
        let gone = start(Self.exited, under: agent)
        world.tick()
        gone.forEach { world.exit($0) }
        let running = start(Self.running - 1, under: agent)
        eventsBefore = world.events.count
        world.tick()
        running.forEach { world.exit($0) }
        world.exit(agent)
        agent = world.start(20, .otherAgent)
        start(Self.exited, under: agent).forEach { world.exit($0) }
        last = start(Self.running - 1, under: agent).last ?? agent
    }

    private mutating func start(_ count: Int, under parent: ProcessKey) -> [ProcessKey] {
        (0 ..< count).map { _ in
            pid += 1
            return world.start(pid, .curl, parent: parent)
        }
    }

    /// Ends one of them, and starts a program outside every session in its place.
    mutating func startOutside() -> ProcessKey {
        world.tick()
        world.exit(last)
        return world.start(21, .curl)
    }
}

@Suite("Session engine: the room its memory has", .hangCeiling)
struct SessionEngineRoomTests {
    @Test func `the most a stream may hold, replaced at one moment by as much, pushes nothing out`() throws {
        var storm = ReplacedAtOnce()
        let outside = storm.startOutside()
        var engine = Engine.fixture()
        var applied = 0
        engine.run(storm.world, from: &applied)

        #expect(ProcessStreamAudit.violations(
            in: [.resynchronized] + storm.world.events, capabilities: .demo, personUserID: 501, finished: true
        ).isEmpty)
        #expect(engine.table.exitedCount == ReplacedAtOnce.exited)
        #expect(engine.memory.count == ReplacedAtOnce.running + ReplacedAtOnce.exited - 1)
        #expect(engine.memory.evictions == 0)
        // So nothing says that a program outside sessions, started after it, may have been in one.
        let answer = try #require(engine.answer(for: outside))
        #expect(answer.attribution.session == nil)
        #expect(!answer.mayHaveLostSession)
    }

    @Test func `with one place fewer, it lets one go, and every answer of no session after that says so`() throws {
        var storm = ReplacedAtOnce()
        let outside = storm.startOutside()
        var limits = SessionEngineLimits()
        limits.memoryCapacity = Engine.fixture().memory.capacity - 1
        var engine = Engine.fixture(limits: limits)
        var applied = 0
        engine.run(storm.world, from: &applied)

        #expect(engine.memory.evictions == 1)
        #expect(try #require(engine.answer(for: outside)).mayHaveLostSession)
    }

    /// What happens today, and no room in the memory changes it. A tool that a shell started goes on in the background
    /// after the shell has exited; what the recognizer recognizes changes, by a new file here, or by the person's word;
    /// and the table, at its limit of exited records, lets go of the shell's. A walk up from what the tool starts then
    /// stops at the tool, and the engine does not ask what it answered for the tool itself.
    @Test(arguments: [(change: true, exits: 5), (change: true, exits: 2), (change: false, exits: 5)])
    func `a stated limit: after a change, a tool whose dead shell the table let go of starts what is in doubt`(
        change: Bool,
        exits: Int
    ) throws {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 4
        var engine = Engine.fixture(limits: limits)
        var world = EngineWorld()
        var applied = 0
        let window = world.start(700, .shell)
        let shell = world.start(701, .shell, parent: window)
        let tool = world.start(702, .node, parent: shell)
        world.tick()
        world.exit(shell)
        engine.run(world, from: &applied)
        if change {
            engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
            engine.settle()
        }
        world.tick()
        let short = (0 ..< exits).map { world.start(Int32(800 + $0), .curl, parent: window) }
        world.tick()
        short.forEach { world.exit($0) }
        world.tick()
        let started = world.start(900, .curl, parent: tool)
        let other = world.start(901, .curl, parent: window)
        engine.run(world, from: &applied)

        let isLetGo = exits > 4
        #expect((engine.table.process(shell) == nil) == isLetGo)
        #expect(engine.memory.evictions == 0)
        #expect(try #require(engine.answer(for: tool)).mayHaveLostSession == false)
        #expect(try #require(engine.answer(for: started)).mayHaveLostSession == (change && isLetGo))
        #expect(try #require(engine.answer(for: other)).mayHaveLostSession == false)
    }
}
