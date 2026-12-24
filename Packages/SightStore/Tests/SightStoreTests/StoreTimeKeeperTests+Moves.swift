// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
@testable import SightStore
import Testing

/// What a correction reaches (store.md §7).
extension StoreTimeKeeperTests {
    /// A pull reads the clock and then waits for the database: the Mac sleeps there, or another write is long, and the
    /// pipeline's batch comes first. What was seen within a minute of that moment moves. What was seen later does not,
    /// for good: a limit that store.md names, held here as it is.
    @Test(arguments: [(45.0, true), (75, false)])
    func `what is stored while a pull that corrects the clock waits moves for a minute`(
        seconds: Double,
        moves: Bool
    ) async throws {
        let time = try await TimedStore.make(aheadBy: 3600)
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 3)
        time.setWall(aheadBy: 0)
        let stored = try await time.metrics.loadedProgress()
        var next = stored
        next.clock = try await time.metrics.stepClock(stored, now: time.clock.now()).state
        await bench.pass(seconds)
        await bench.appear(PipelineFlow(2, .app(10), at: time.elapsed))
        await bench.pass(5)
        await bench.commit()
        #expect(try await time.number("SELECT count(*) FROM flow") == 2)
        #expect(try await time.metrics.transaction("clock", from: stored, to: next) { _ in })

        try await time.pass(&bench, minutes: 2)
        #expect(time.storeTime == time.elapsed)
        #expect(try await time.times("started", of: "flow_run") == [[0]])
        #expect(try await time.times("first_seen", of: "flow") == [[0], [180 + seconds + (moves ? 0 : 3600)]])
        #expect(bench.core.counts.writesFailed == 0)
    }

    /// Two corrections of 40 seconds, each nearest to a minute. Both together are nearest to one minute too, by which
    /// the minutes written after them are moved.
    @Test func `minutes of coverage follow each other after several corrections`() async throws {
        let time = try await TimedStore.make()
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 3)
        for ahead in [40.0, 80] {
            time.setWall(aheadBy: ahead)
            try await time.pass(&bench, minutes: 2)
        }
        #expect(time.flows.database.time.life?.moved == 80)
        let minutes = try await time.times("minute", of: "flow_coverage")
        #expect(minutes == (1 ... 8).map { [Double($0) * 60] })
    }
}
