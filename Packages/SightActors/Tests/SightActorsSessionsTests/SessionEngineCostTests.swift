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

    /// One event a moment, settled: what each costs when a session going on has many members and its root has exited,
    /// and when many ended sessions are kept because a member of each still runs.
    @Test(arguments: [2000, 8000])
    func `the cost of an event beside many members or many kept ended sessions`(count: Int) {
        // A launcher of the agent exits, leaving an agent child holding the session open and `count` shells below it.
        var world = EngineWorld()
        let launcher = world.start(700, .agent)
        let child = world.start(701, .agent, parent: launcher)
        let shells = (0 ..< count).map { world.start(Int32(10000 + $0), .shell, parent: child) }
        world.tick()
        world.exit(launcher)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let folders = ["/Users/example/dev/acme-api", "/Users/example/dev/storefront"]
        for index in 0 ..< 2000 {
            world.tick()
            world.chdir(shells[index % count], folders[index / count % 2])
        }
        let held = Self.oneEventAMoment(&engine, world.events[applied...])
        #expect(engine.session(launcher)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))

        // `count` / 2 agents, each leaving a server running when it exits: their ended sessions are all kept.
        var kept = EngineWorld()
        let other = kept.start(600, .shell)
        for index in 0 ..< count / 2 {
            let agent = kept.start(Int32(10000 + 2 * index), .agent)
            kept.start(Int32(10001 + 2 * index), .tmux, parent: agent)
            kept.exit(agent)
        }
        var many = Engine.fixture()
        var keptApplied = 0
        many.run(kept, from: &keptApplied)
        for index in 0 ..< 2000 {
            kept.tick()
            kept.chdir(other, folders[index % 2])
        }
        let besideEnded = Self.oneEventAMoment(&many, kept.events[keptApplied...])
        #expect(many.sessions.count == count / 2)
        print(
            "Session engine: one event a moment beside \(count) members of a session held open by another,",
            "\(held) ns an event; beside \(count / 2) ended sessions kept for their members, \(besideEnded) ns"
        )
    }

    /// Applies each event and settles after it, and gives the nanoseconds an event took.
    static func oneEventAMoment(_ engine: inout Engine, _ events: ArraySlice<ProcessEvent>) -> Double {
        let took = ContinuousClock().measure {
            for event in events {
                engine.apply(event)
                engine.settle()
            }
        }
        return took / .nanoseconds(1) / Double(events.count)
    }

    @Test func `the memory alone, reserved when made or as it fills`() {
        for reserving in [AttributionMemory.Reservation.whenMade, .asNeeded] {
            let start = Self.heap()
            let memory = AttributionMemory(capacity: 2 * Self.places, began: EngineWorld.began, reserving: reserving)
            let made = Self.heap()
            print("Attribution memory of 24,572, reserved \(reserving): made,", made.bytes - start.bytes, "bytes")
            withExtendedLifetime(memory) {}
        }
    }

    /// A world of `count` processes as a stream. For 800, most are `launchd`'s children in no session and a few are in
    /// four agent sessions; for the full count, 8,190 run and 4,096 have exited, all in forty sessions.
    static func world(of count: Int) -> [ProcessEvent] {
        var world = EngineWorld()
        let running = min(count, ProviderStream.openRecordLimit)
        let sessions = count > 1000 ? 40 : 4
        let terminal = world.start(90, .terminal)
        var roots: [ProcessKey] = []
        for index in 0 ..< sessions {
            let shell = world.start(Int32(91 + index * 2), .shell, parent: terminal)
            roots.append(world.start(Int32(92 + index * 2), index % 2 == 0 ? .agent : .otherAgent, parent: shell))
        }
        world.tick()
        var pid: Int32 = 1000
        var keys: [ProcessKey] = []
        let inSessions = count > 1000 ? running : 160
        for index in 0 ..< running - 1 - 2 * sessions {
            pid += 1
            keys.append(index < inSessions ? world.start(pid, .curl, parent: roots[index % roots.count]) :
                world.start(pid, .node))
        }
        world.tick()
        for index in 0 ..< max(0, count - running) {
            // Each exit is replaced by a new process, so as many run as the stream can hold.
            world.exit(keys[index])
            pid += 1
            world.start(pid, .curl, parent: roots[index % roots.count])
            if index % 500 == 0 {
                world.tick(0.001)
            }
        }
        return world.events
    }

    /// What an engine holds when made and after a world of so many processes. Each count is best run alone (set
    /// `SIGHT_MEASURE_PROCESSES` to it), since what one test frees can be reused by the next.
    @Test(arguments: [0, 800, ProviderStream.openRecordLimit + ProcessTableState.defaultExitedLimit])
    func `the memory of an engine at its default capacity`(processes: Int) {
        let only = ProcessInfo.processInfo.environment["SIGHT_MEASURE_PROCESSES"].flatMap { Int($0) }
        guard only.map({ $0 == processes }) ?? true else { return }
        let events = processes > 0 ? Self.world(of: processes) : []
        _ = Engine.fixture()
        let empty = Self.heap()
        var engine = Engine.fixture()
        let made = Self.heap()
        events.forEach { engine.apply($0) }
        engine.settle()
        let after = Self.heap()
        var table = ProcessTableState()
        let tableBefore = Self.heap()
        events.forEach { table.apply($0) }
        let tableAfter = Self.heap()
        print(
            "Session engine with \(processes) processes: made, \(made.bytes - empty.bytes) bytes; after,",
            "\(after.bytes - empty.bytes) bytes (table \(engine.table.count), \(engine.table.exitedCount) exited;",
            "remembered \(engine.memory.count); a table alone \(tableAfter.bytes - tableBefore.bytes) bytes)"
        )
        #expect(engine.memory.evictions == 0)
        withExtendedLifetime((engine, table)) {}
    }
}
