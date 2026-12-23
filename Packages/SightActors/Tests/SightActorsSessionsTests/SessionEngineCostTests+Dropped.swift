// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

extension SessionEngineCostTests {
    /// What an engine holds when every exited record its table has room for is the root of a session of its own, all
    /// dropped but the latest: it remembers the program of each. Best run alone, as the memory of an engine is.
    @Test func `the memory of an engine that remembers the programs of dropped sessions`() {
        var world = EngineWorld()
        world.start(90, .shell)
        // All within the time that the table keeps an exited record, and more of them than it has room for.
        for index in 0 ..< ProcessTableState.defaultExitedLimit + 504 {
            world.tick(0.005)
            let agent = world.start(Int32(1000 + index), .agent)
            world.tick(0.005)
            world.exit(agent)
        }
        let events = world.events
        _ = Engine.fixture()
        let empty = Self.heap()
        var engine = Engine.fixture()
        events.forEach { engine.apply($0) }
        engine.settle()
        let after = Self.heap()
        print(
            "Session engine with \(engine.table.exitedCount) exited roots, the programs of",
            "\(engine.droppedPrograms.count) dropped sessions remembered: \(after.bytes - empty.bytes) bytes"
        )
        let kept = SessionEngineLimits().endedSessionLimit
        #expect(engine.table.exitedCount == ProcessTableState.defaultExitedLimit)
        #expect(engine.droppedPrograms.count == ProcessTableState.defaultExitedLimit - kept)
        withExtendedLifetime(engine) {}
    }
}
