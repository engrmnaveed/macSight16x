// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a person's erase leaves of the rule that a correction moves nothing of an earlier start (store.md §7). It
/// takes every run away, so the numbers of the runs begin again, and a run of this start gets one that a run of an
/// earlier start had.
@Suite(.timeLimit(.minutes(25)))
struct StoreTimeEraseTests {
    /// Sight started for the second time with its clock an hour off. Three minutes later the person erases, and then
    /// the clock is put right: at once, or once the new run has gone on for some minutes.
    @Test(arguments: [3600.0, -3600], [0, 4])
    func `the clock is still followed after an erase in a later start`(error: Double, minutes: Int) async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        await bench.commit()
        first.setWall(aheadBy: error)
        let second = try await first.relaunched(after: 7200)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 3)
        #expect(second.storeTime == second.elapsed + error)

        let erased = second.elapsed
        try await second.store.eraseActivity(at: #require(second.flows.database.storeTime?.time))
        bench.core.erase(at: bench.moment)
        await bench.subscribe([PipelineFlow(3, .app(10), at: second.elapsed)])
        // A connection is held for some seconds before it is written.
        await bench.pass(20)
        await bench.commit()
        try await second.pass(&bench, minutes: minutes)
        #expect(try await second.times("id", of: "flow_run").count == 1)
        #expect(try await second.number("SELECT max(id) FROM flow_run") == 1, "as the first start's run was")

        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 1)
        #expect(second.storeTime == second.elapsed)
        #expect(try await second.times("started", of: "flow_run") == [[erased]])
        #expect(try await second.times("first_seen", of: "flow") == [[erased]])
        #expect(try await second.times("erased_at", of: "flow_progress") == [[erased]])
        try await second.pass(&bench, minutes: 14)
        await bench.commit()
        #expect(bench.core.counts.writesFailed == 0)
        #expect(try await second.number("SELECT offset_settled FROM flow_run") == 1)

        let third = try await second.relaunched(after: 60)
        #expect(third.storeTime == third.elapsed)
    }

    /// Two providers were read at the first start, so at the second the numbers of both runs come again.
    @Test func `each run of this start that gets a number again is this start's`() async throws {
        let first = try await TimedStore.make()
        let sources = [ProviderCapabilities.sampling, .contentFilter(watchOnly: true)]
        try await open(sources, at: 0, in: first)
        first.setWall(aheadBy: -3600)
        let second = try await first.relaunched(after: 7200)
        #expect(second.flows.database.time.life?.runsBefore == 2)
        try await second.store.eraseActivity(at: #require(second.flows.database.storeTime?.time))
        try await open(sources, at: second.elapsed - 3600, in: second)
        #expect(second.flows.database.time.life?.runsBefore == 0)
        second.setWall(aheadBy: 0)
        try await second.pass(minutes: 1)
        #expect(second.storeTime == second.elapsed)
        #expect(try await second.times("started", of: "flow_run") == [[7200], [7200]])
    }

    private func open(_ sources: [ProviderCapabilities], at time: Double, in timed: TimedStore) async throws {
        for source in sources {
            _ = try await timed.store.openRun(FlowRun(
                capabilities: source, started: Made.time(time), streamOffset: 0, offsetSettled: false
            ))
        }
    }
}
