// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What the room of the engine's memory costs in bytes (`SessionEngineRoomTests` says why it is that large). It is set
/// aside as it fills, so the ordinary case must not pay for the worst one: each figure has a ceiling of its own, about
/// a twentieth above what was measured.
///
/// Each is measured in a process of its own, so that no other test's memory counts. An ordinary process and one whose
/// heap is counted exactly give the same within one in a hundred. What an event costs in time is in
/// `SessionEngineCostTests`.
@Suite("Session engine: what the room of its memory costs", .hangCeiling)
struct SessionEngineRoomCostTests {
    /// What an engine whose memory has this many places holds once everything a stream may hold and every exited one
    /// its table keeps are in one session, and once all of them were replaced by as many at one moment.
    static func bytes(places: Int?) -> (full: Int, after: Int) {
        let storm = ReplacedAtOnce()
        var limits = SessionEngineLimits()
        limits.memoryCapacity = places
        _ = Engine.fixture(limits: limits)
        let empty = SessionEngineCostTests.heap().bytes
        var engine = Engine.fixture(limits: limits)
        storm.world.events[..<storm.eventsBefore].forEach { engine.apply($0) }
        engine.settle()
        let full = SessionEngineCostTests.heap().bytes
        storm.world.events[storm.eventsBefore...].forEach { engine.apply($0) }
        engine.settle()
        let after = SessionEngineCostTests.heap().bytes
        // The events are not let go of while the engine is measured, nor the engine.
        withExtendedLifetime((engine, storm)) {}
        return (full - empty, after - empty)
    }

    /// Until such a moment comes, room for both lots costs nothing: a full engine holds about 12 MB with room for them
    /// once or twice. After it, an engine holds 20.0 MB, about 2.5 MB more than with room for them once. That stays for
    /// as long as the engine is there: none of its storage shrinks.
    @Test func `a full engine, and one after everything it held was replaced at one moment`() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
            let once = Self.bytes(places: SessionEngineCostTests.places)
            let twice = Self.bytes(places: nil)
            print(
                "Bytes of a full engine, and after all it held was replaced at one moment: \(twice);",
                "with half the room in its memory: \(once)"
            )
            // Less than half would mean that nothing was measured.
            #expect((6_000_000 ... 12_700_000).contains(twice.full))
            #expect((10_000_000 ... 21_000_000).contains(twice.after))
            // The first of the two also pays for what is set aside once in a process.
            #expect(abs(twice.full - once.full) < 300_000)
            #expect((1_000_000 ... 3_000_000).contains(twice.after - once.after))
        }
        Self.show(result)
    }

    /// Shows the figures a process of its own printed.
    private static func show(_ result: ExitTest.Result?) {
        let output = result.flatMap { String(bytes: $0.standardOutputContent, encoding: .utf8) } ?? ""
        output.split(separator: "\n").filter { $0.hasPrefix("Bytes of") }.forEach { print($0) }
    }

    /// The most the memory can hold at all: every place is taken by the root of a session inside four others, and each
    /// ran another agent before, so as many chains again are kept only for the roots. It is 22.3 MB, and takes 24,572
    /// programs known as agents within two moments.
    @Test func `the memory with every place and every chain it has room for`() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
            let room = Engine.fixture().memory.capacity
            let outer = (0 ..< SessionChain.limit).map {
                engineRoot(ProcessKey(pid: Int32(10 + $0), startMicroseconds: 1))
            }
            let start = SessionEngineCostTests.heap()
            var memory = AttributionMemory(capacity: room, began: EngineWorld.began, reserving: .asNeeded)
            for index in 0 ..< room {
                let key = ProcessKey(pid: Int32(index), startMicroseconds: Int64(index) + 2)
                for agent in [EngineRegistry.agent, EngineRegistry.otherAgent] {
                    // Each chain has storage of its own, as one built for its session has.
                    let chain = SessionChain(sessions: outer.map(\.self), leftOut: 0, isComplete: true)
                    memory.remember(engineRoot(key, agent), chain: chain, for: key)
                }
            }
            let held = SessionEngineCostTests.heap().bytes - start.bytes
            print("Bytes of the memory with every place and chain it has room for: \(held)")
            #expect(memory.count == room)
            #expect(memory.chains.count == 2 * room)
            #expect(memory.evictions == 0)
            #expect((11_000_000 ... 23_500_000).contains(held))
            withExtendedLifetime(memory) {}
        }
        Self.show(result)
    }
}
