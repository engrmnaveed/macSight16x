// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// How much one step of the job does when much ends at once at the end of a day whose every hour was busy (store.md
/// §15.10). A step's cost is that of the hours it makes again, whatever they hold, so hours are counted here and time
/// is not.
struct FlowJobBusyDayTests {
    private static let reached = "SELECT rolled_through_rev = next_rev - 1 FROM flow_progress"

    @Test(arguments: [true, false])
    func `a step makes four hours again at the most, and three steps are enough for twelve`(
        isInOrder: Bool
    ) async throws {
        let fixture = try await Self.evening(connections: 2400, ends: 2000, isInOrder: isInOrder)
        var before = try await Self.ended(.hour, fixture)
        var made: [Int] = []
        var progress = FlowRollUps.Progress()
        while !progress.isAll, made.count < 10 {
            progress = try await Self.step(fixture, after: progress)
            let after = try await Self.ended(.hour, fixture)
            made.append(zip(before, after).count { $0 != $1 })
            before = after
        }
        #expect(made == [4, 4, 4])
        #expect(before.reduce(0, +) == 2000)
        #expect(try await fixture.rows(Self.reached) == [["1"]])
    }

    /// What the first step has made is known only to its own call. The next one finds the rest by the saved revision.
    /// More end than one step reads, so an hour is made with some of its minutes still to come.
    @Test func `a call cut off among ends in no order leaves the rest to the next`() async throws {
        let fixture = try await Self.evening(connections: 3600, ends: 3600, isInOrder: false)
        #expect(try await !Self.step(fixture).isAll)
        #expect(try await Self.ended(.hour, fixture).count { $0 > 0 } == 4)
        try await fixture.store.runJobs(at: Made.time(900))
        #expect(try await Self.ended(.hour, fixture) == [Int](repeating: 300, count: 12))
        #expect(try await Self.ended(.minute, fixture) == [Int](repeating: 5, count: 720))
        #expect(try await fixture.rows(Self.reached) == [["1"]])
    }

    /// The pipeline writes in between two steps, here to a minute the first has made.
    @Test func `a change between two steps of a call is taken by the second`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flows = try (0 ..< 5).map { try MadeFlow.seen(UInt8($0 + 1), at: Double($0) * 3600) }
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
        let first = try await Self.step(fixture)
        try #require(!first.isAll)
        try await fixture.write(flows[0].ended(at: 5 * 3600).updated())
        #expect(try await Self.step(fixture, after: first).isAll)
        #expect(try await Self.ended(.hour, fixture) == [1, 0, 0, 0, 0])
    }

    // MARK: - Helpers

    /// A store whose roll-ups hold twelve busy hours, some of whose connections have ended since.
    private static func evening(connections: Int, ends: Int, isInOrder: Bool) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        let day = try BusyHours(fixture, connections: connections, ends: ends)
        try await fixture.store.write(day.opened())
        try await fixture.store.runJobs(at: Made.time(0))
        try await #require(fixture.rows(reached) == [["1"]])
        try await fixture.store.write(day.ended(isInOrder: isInOrder))
        return fixture
    }

    private static func step(
        _ fixture: FlowStoreFixture,
        after progress: FlowRollUps.Progress = FlowRollUps.Progress()
    ) async throws -> FlowRollUps.Progress {
        try await fixture.flows.pool.write { connection in
            var rollUps = try FlowRollUps(connection, classifier: MadeServices.classifier)
            return try rollUps.step(after: progress)
        }
    }

    /// How many connections each minute or each hour says have ended.
    private static func ended(_ tier: RollUpTier, _ fixture: FlowStoreFixture) async throws -> [Int] {
        try await fixture.rows(tier == .minute
            ? "SELECT sum(ended) FROM flow_minute GROUP BY minute ORDER BY minute"
            : "SELECT sum(ended) FROM flow_hour GROUP BY hour ORDER BY hour").compactMap { $0.first.flatMap(Int.init) }
    }
}
