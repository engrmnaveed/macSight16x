// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
@testable import SightStore
import Testing

/// How far a run was read is never past a connection that is still held. So a crash can leave some seconds of what was
/// stored after that one: past what was read, and settled and counted all the same.
extension StoreTimeMeetingTests {
    private static let day = 86400.0

    /// The times that the run of `cutOff()` stored, all but the first two later than the run was read.
    private static let left: [String: [[Double?]]] = [
        "connections": [[0], [600], [893]], "found gone": [[898]], "sessions": [[893]], "exits": [[898]],
    ]

    private static func left(_ time: TimedStore) async throws -> [String: [[Double?]]] {
        try await [
            "connections": time.times("first_seen", of: "flow", where: "run = 1"),
            "found gone": time.times("end_time", of: "flow", where: "run = 1 AND end_in_gap = 0"),
            "sessions": time.times("first_seen", of: "session"),
            "exits": time.times("exit_time", of: "process", where: "exit_time IS NOT NULL"),
        ]
    }

    /// A run of a quarter of an hour and a second, with the right clock: its time is settled, and the jobs have counted
    /// it. Nobody can say whose the connection is that it sees at 890, so that one is held. At 893 it sees another and
    /// hears of an agent's session, and at 898 it finds a third gone with its program. Then it is cut off.
    private func cutOff() async throws -> TimedStore {
        let first = try await TimedStore.make()
        let (app, brief) = (PipelineProgram.app(10), PipelineProgram.app(12, "Brief"))
        var slow = PipelineProgram.app(11, "Slow")
        slow.knownAt = nil
        var bench = StoreBench(first.store, [app, slow, brief], at: 0, by: first)
        await bench.subscribe([PipelineFlow(1, app)])
        try await first.pass(&bench, minutes: 10)
        let third = PipelineFlow(2, brief, at: first.elapsed)
        await bench.appear(third)
        try await first.pass(&bench, minutes: 4)
        for _ in 0 ..< 10 {
            await bench.pass(5)
            await bench.endLook()
        }
        await bench.appear(PipelineFlow(3, slow, at: first.elapsed))
        await bench.pass(3)
        await bench.appear(PipelineFlow(4, app, at: first.elapsed))
        try await first.store.write(FlowBatch(sessions: [MadeSession(firstSeen: first.elapsed).session()]))
        await bench.pass(5)
        bench.send(.ended(third.record(lastSeen: 893, end: first.elapsed)), of: third)
        await bench.endLook()
        await bench.commit()
        try await first.store.write(FlowBatch(exits: [
            FlowProcessExit(process: brief.key, time: Made.time(first.elapsed), isExact: false),
        ]))
        await bench.pass(3)
        try await first.pull()
        try await first.runJobs()
        #expect(try await first.times("read_through", of: "flow_run") == [[890]])
        #expect(try await first.settled() == [1])
        #expect(try await Self.left(first) == Self.left)
        try await expectCountedOnce(first)
        return first
    }

    /// The clock of the next start says a moment between how far the run was read and the last thing it stored, or one
    /// from long before, and is right two minutes later. Sight was off for some seconds, or for a day and an hour.
    @Test(arguments: [4.0, 90000], [892.0, 896, -4500])
    func `what a crash left past the end of its run is not taken along`(off: Double, says: Double) async throws {
        let first = try await cutOff()
        first.setWall(aheadBy: says - off - first.elapsed)
        let second = try await first.relaunched(after: off)
        #expect(try #require(second.storeTime) > 898)
        var bench = await second.bench(5)
        try await second.pass(&bench, minutes: 2)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed)
        #expect(try await Self.left(second) == Self.left)
        try await expectCountedOnce(second)
    }

    /// The next start is right, and its clock is then set back by some seconds: to between the two, which is not
    /// followed, or to just after the last thing the run stored, which is.
    @Test(arguments: [(-13.0, 0.0), (-9, 0), (-6, -6)])
    func `a correction back stops at what a crash left`(error: Double, followed: Double) async throws {
        let second = try await cutOff().relaunched(after: 4)
        #expect(second.storeTime == 905)
        var bench = await second.bench(5)
        try await second.pass(&bench, minutes: 2)
        second.setWall(aheadBy: error)
        try await second.pass(&bench, minutes: 2)
        #expect(second.storeTime == second.elapsed + followed)
        second.setWall(aheadBy: 3600)
        try await second.pass(&bench, minutes: 12)
        #expect(second.storeTime == second.elapsed + 3600)
        #expect(try await Self.left(second) == Self.left)
        try await expectCountedOnce(second)
    }

    /// The next start is five days behind, and then its clock is set forward to between the two. What it wrote cannot
    /// be told apart by its time from what lies there, so the correction after that is not followed.
    @Test func `a start that is set forward to what a crash left takes none along`() async throws {
        let first = try await cutOff()
        first.setWall(aheadBy: -5 * Self.day)
        let second = try await first.relaunched(after: 4)
        var bench = await second.bench(5)
        try await second.pass(&bench, minutes: 2)
        #expect(second.storeTime == second.elapsed - 5 * Self.day)
        second.setWall(aheadBy: -12)
        try await second.pass(&bench, minutes: 2)
        #expect(try await second.times("started", of: "flow_run", where: "id = 2") == [[893]])
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 10)
        #expect(second.storeTime == second.elapsed - 12)
        try await second.pass(&bench, minutes: 2)
        #expect(try await Self.left(second) == Self.left)
        try await expectCountedOnce(second)
    }
}
