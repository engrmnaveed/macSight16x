// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Measures what an event costs the session engine, and what the engine costs when its memory is full. It is only
/// meaningful in a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=sessions swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightActors --filter SessionEngineCostTests
///
/// The results are printed; the figures in docs/engineering/actors-and-agents.md §4 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "sessions"))
struct SessionEngineCostTests {
    /// Heap blocks and bytes in use.
    static func heap() -> (blocks: Int, bytes: Int) {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return (Int(statistics.blocks_in_use), Int(statistics.size_in_use))
    }

    /// A terminal's shell with an agent under it, 600 processes in the agent's session in chains of six, and an engine
    /// that has resolved them all.
    struct Busy {
        var world = EngineWorld()
        var engine = Engine.fixture()
        var agent: ProcessKey
        var applied = 0

        init() {
            let terminal = world.start(500, .terminal)
            let shell = world.start(501, .shell, parent: terminal)
            agent = world.start(700, .agent, parent: shell)
            var parent = agent
            for index in 0 ..< 600 {
                parent = world.start(Int32(1000 + index), .shell, parent: index % 6 == 0 ? agent : parent)
            }
            engine.run(world, from: &applied)
        }

        /// Applies every event not yet applied and settles, and gives the nanoseconds an event took.
        mutating func measure() -> (events: Int, nanoseconds: Double) {
            let events = Array(world.events[applied...])
            applied = world.events.count
            let took = ContinuousClock().measure {
                for event in events {
                    engine.apply(event)
                }
                engine.settle()
            }
            return (events.count, took / .nanoseconds(1) / Double(events.count))
        }
    }

    @Test func `the cost of an event`() {
        var busy = Busy()
        // A tool starts and runs another program at one moment, and exits at the next.
        for index in 0 ..< 20000 {
            busy.world.tick()
            let tool = busy.world.start(Int32(20000 + index % 5000), .curl, parent: busy.agent)
            busy.world.exec(tool, .node)
            busy.world.tick()
            busy.world.exit(tool)
        }
        // The table alone, and the table with the resolver asked once for each event's process, for comparison.
        var table = busy.engine.table
        var memory = busy.engine.memory
        let tail = Array(busy.world.events[busy.applied...])
        let tableOnly = ContinuousClock().measure {
            tail.forEach { table.apply($0) }
        } / .nanoseconds(1) / Double(tail.count)
        table = busy.engine.table
        let resolver = busy.engine.resolver
        let withResolver = ContinuousClock().measure {
            for event in tail {
                table.apply(event)
                if case let .appeared(process) = event {
                    _ = resolver.resolve(process.key, in: table, memory: &memory)
                }
            }
        } / .nanoseconds(1) / Double(tail.count)
        let before = Self.heap()
        let (events, nanoseconds) = busy.measure()
        let after = Self.heap()
        print(
            "Session engine: \(events) events of short-lived tools, \(nanoseconds) ns an event (the table alone",
            "\(tableOnly) ns, with one answer per start \(withResolver) ns); heap blocks",
            before.blocks,
            "->",
            after.blocks,
            "; evictions",
            busy.engine.memory.evictions
        )
        #expect(busy.engine.session(busy.agent)?.counts.joined == 20600)
    }

    @Test func `the cost of looks of a hundred events`() {
        var busy = Busy()
        // Each look, 50 tools start and the 50 of the look before exit.
        var previous: [ProcessKey] = []
        for look in 0 ..< 400 {
            busy.world.tick()
            previous.forEach { busy.world.exit($0) }
            previous = (0 ..< 50)
                .map { busy.world.start(Int32(20000 + (look % 2) * 50 + $0), .curl, parent: busy.agent) }
        }
        let (events, nanoseconds) = busy.measure()
        print("Session engine: \(events) events in looks of 100, \(nanoseconds) ns an event")
        // One moment of many starts: what a moment's end costs is spread over all of them.
        var once = Busy()
        for index in 0 ..< 10000 {
            once.world.start(Int32(20000 + index), .curl, parent: once.agent)
        }
        let (all, each) = once.measure()
        print("Session engine: \(all) starts at one moment, \(each) ns an event")
        #expect(once.engine.memory.evictions == 0)
        #expect(busy.engine.memory.evictions == 0)
    }

    @Test func `the memory of an engine at its default capacity`() {
        let start = Self.heap()
        let memory = AttributionMemory(capacity: 12286, began: EngineWorld.began)
        let memoryMade = Self.heap()
        print("Attribution memory of 12,286: made,", memoryMade.bytes - start.bytes, "bytes", memory.capacity)
        let empty = Self.heap()
        var engine = Engine.fixture()
        let made = Self.heap()
        var world = EngineWorld()
        let capacity = ProviderStream.openRecordLimit + ProcessTableState.defaultExitedLimit
        let agent = world.start(700, .agent)
        for index in 1 ..< capacity {
            world.start(Int32(1000 + index), .curl, parent: agent)
        }
        var applied = 0
        engine.run(world, from: &applied)
        let full = Self.heap()
        print(
            "Session engine: made, \(made.bytes - empty.bytes) bytes; with \(engine.memory.count) processes",
            "remembered and tracked, \(full.bytes - empty.bytes) bytes"
        )
        #expect(engine.memory.evictions == 0)
    }
}
