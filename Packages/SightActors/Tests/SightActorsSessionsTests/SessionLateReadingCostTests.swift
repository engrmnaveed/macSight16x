// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What an app meets as it starts: every process the provider holds, none of whose signatures is read yet. They are
/// read one after another from then on, as often a child's before its parent's as after.
///
/// Every process rests on the one above it, the most the engine has to note: agents under a shell, each with tools in
/// chains of six. Before the readings, as many others as asked start under the last agent and exit unread.
struct NothingRead {
    let count: Int
    let exited: Int
    private(set) var world = EngineWorld()
    /// How many of the events are the opening, and how many are before the readings, which come one a moment.
    private(set) var opened = 0
    private(set) var unread = 0
    private(set) var agents: [ProcessKey] = []

    init(_ count: Int, exited: Int = 0) {
        self.count = count
        self.exited = exited
        var programs: [(key: ProcessKey, program: EngineProgram)] = []
        func start(_ program: EngineProgram, under parent: ProcessKey?) -> ProcessKey {
            let key = world.start(Int32(1000 + programs.count), program.unread, parent: parent)
            programs.append((key, program))
            return key
        }
        let shell = start(.shell, under: nil)
        while programs.count < count {
            let agent = start(agents.count.isMultiple(of: 2) ? .agent : .otherAgent, under: shell)
            agents.append(agent)
            var parent = agent
            for index in 0 ..< min(99, count - programs.count) {
                parent = start(index % 6 == 0 ? .shell : .node, under: index % 6 == 0 ? agent : parent)
            }
        }
        opened = world.events.count
        for index in 0 ..< exited {
            world.tick(0.001)
            let key = world.start(Int32(20000 + index), EngineProgram.curl.unread, parent: agents.last ?? shell)
            world.tick(0.001)
            world.exit(key)
        }
        unread = world.events.count
        var random = SeededGenerator(state: 29)
        for index in programs.indices.reversed() {
            programs.swapAt(index, random.below(index + 1))
        }
        for (key, program) in programs {
            world.tick(0.001)
            world.exec(key, program)
        }
    }
}

/// What the engine notes for a program read late, in bytes (actors-and-agents §4, "Cost"). It notes something only for
/// processes the table holds that are still to be read, or whose answers rest on one that is, so it is bounded as the
/// answers are, and an engine with everything read holds nothing of it. Each figure has a ceiling, about a twentieth
/// above what was measured.
///
/// Measured in a process of its own, so that no other test's memory counts.
@Suite("Session engine: what noting late readings costs", .hangCeiling)
struct SessionLateReadingCostTests {
    @Test func `the bytes of a full engine with nothing read, and once all is read`() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
            let start = NothingRead(ProviderStream.openRecordLimit, exited: SessionEngineLimits().exitedLimit)
            _ = Engine.fixture()
            let empty = SessionEngineCostTests.heap().bytes
            var engine = Engine.fixture()
            start.world.events[..<start.unread].forEach { engine.apply($0) }
            engine.settle()
            let unread = SessionEngineCostTests.heap().bytes - empty
            #expect(engine.tracked.count == start.count + start.exited)
            #expect(engine.notes.count == engine.tracked.count)
            #expect(engine.restingOn.values.reduce(0) { $0 + $1.count } == engine.tracked.count - 1)
            start.world.events[start.unread...].forEach { engine.apply($0) }
            engine.settle()
            let read = SessionEngineCostTests.heap().bytes - empty
            // Once everything is read there are no notes, and no room is held for any.
            #expect(engine.sessions.count == start.agents.count)
            #expect(engine.notes.capacity == 0 && engine.restingOn.capacity == 0)

            var other = Engine.fixture()
            start.world.events[..<start.unread].forEach { other.apply($0) }
            other.settle()
            let held = SessionEngineCostTests.heap().bytes
            other.notes = [:]
            other.restingOn = [:]
            let notes = held - SessionEngineCostTests.heap().bytes
            print("Bytes of a full engine with nothing read: \(unread), its notes \(notes); once all is read: \(read)")
            // Less than half would mean that nothing was measured.
            #expect((1_800_000 ... 3_850_000).contains(notes))
            #expect((6_600_000 ... 14_000_000).contains(unread))
            #expect((6_500_000 ... 13_900_000).contains(read))
            withExtendedLifetime((engine, other, start)) {}
        }
        let output = result.flatMap { String(bytes: $0.standardOutputContent, encoding: .utf8) } ?? ""
        output.split(separator: "\n").filter { $0.hasPrefix("Bytes of") }.forEach { print($0) }
    }
}

extension SessionEngineCostTests {
    /// What an event takes when the app starts with nothing read, at a usual number of processes and at the most a
    /// stream may hold: in the opening, as the signatures come one a moment, and for the one reading that corrects the
    /// most, an agent's that started everything else.
    @Test(arguments: [600, ProviderStream.openRecordLimit])
    func `the time of an event as programs are read late`(count: Int) {
        let start = NothingRead(count)
        var engine = Engine.fixture()
        let opening = ContinuousClock().measure {
            start.world.events[..<start.opened].forEach { engine.apply($0) }
            engine.settle()
        } / .nanoseconds(1) / Double(start.opened)
        let readings = Self.oneEventAMoment(&engine, start.world.events[start.unread...])

        var world = EngineWorld()
        let agent = world.start(700, EngineProgram.agent.unread)
        for index in 0 ..< count - 1 {
            world.start(Int32(1000 + index), .node, parent: agent)
        }
        var one = Engine.fixture()
        var applied = 0
        one.run(world, from: &applied)
        world.tick()
        world.exec(agent, .agent)
        let most = Self.oneEventAMoment(&one, world.events[applied...])
        #expect(one.session(agent)?.counts.joined == count - 1)
        print(
            "Session engine with \(count) processes, nothing read: \(opening) ns an event of the opening,",
            "\(readings) ns a reading; the reading of an agent that started all the others, \(most) ns"
        )
    }
}
