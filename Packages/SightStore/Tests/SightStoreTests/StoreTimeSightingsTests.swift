// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
@testable import SightStore
import Testing

/// When something was first seen, where a start stood before the runs of earlier ones for a while (store.md §7). An
/// agent's program connects, so that there is a session to see too.
@Suite(.timeLimit(.minutes(5)))
struct StoreTimeSightingsTests {
    private static let day = 86400.0
    private static let tool = PipelineProgram.tool(10)
    private static let tables = ["actor", "contact", "destination", "process", "session"]

    /// What says when something was first seen, each of one row here, and what it says.
    private static func sightings(_ time: TimedStore) async throws -> [String: [[Double?]]] {
        var found: [String: [[Double?]]] = [:]
        for table in tables {
            let condition = table == "destination" ? "id <> 1" : "1"
            found[table] = try await time.times("first_seen", of: table, where: condition)
        }
        found["flow_progress"] = try await time.times("contacts_since", of: "flow_progress")
        return found
    }

    private static func all(_ time: Double) -> [String: [[Double?]]] {
        Dictionary(uniqueKeysWithValues: (tables + ["flow_progress"]).map { ($0, [[time]]) })
    }

    /// Five days after a run, the clock is eight days behind for two minutes. The same agent connects to the same
    /// place.
    @Test func `a start that was behind for a while leaves the first sightings of an earlier run`() async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1, of: Self.tool)
        try await first.pass(&bench, minutes: 20)
        #expect(try await Self.sightings(first) == Self.all(0))
        first.setWall(aheadBy: -8 * Self.day)
        let second = try await first.relaunched(after: 5 * Self.day)
        // Another connection to where the first one went.
        bench = await second.bench(251, of: Self.tool)
        // The feed of the sessions tells of the agent's as of anything it sees for the first time.
        try await second.store.write(FlowBatch(sessions: [MadeSession(firstSeen: second.pipelineTime).session()]))
        try await second.pass(&bench, minutes: 2)
        let behind = try #require(await second.times("started", of: "flow_run")[0][0])
        #expect(behind < -2 * Self.day)
        #expect(try await Self.sightings(second) == Self.all(behind))

        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed)
        #expect(try await Self.sightings(second) == Self.all(0))
    }

    /// The other way round: an earlier run was three days ahead, and the next start, further ahead, is put right and
    /// then stands before it.
    @Test func `a start that is put back before an earlier run was the first to see`() async throws {
        let first = try await TimedStore.make(aheadBy: 3 * Self.day)
        var bench = await first.bench(1, of: Self.tool)
        try await first.pass(&bench, minutes: 20)
        first.setWall(aheadBy: 10 * Self.day)
        let second = try await first.relaunched(after: 60)
        bench = await second.bench(251, of: Self.tool)
        try await second.pass(&bench, minutes: 2)
        #expect(try await Self.sightings(second) == Self.all(3 * Self.day))
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed)
        let began = try #require(await second.times("started", of: "flow_run")[0][0])
        #expect(began < Self.day)
        #expect(try await Self.sightings(second) == Self.all(began))
    }
}
