// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightFlows
@testable import SightStore
import Testing

/// A start whose clock is wrong can come to stand among the runs of earlier ones. What is settled or counted there
/// never moves with it (store.md §7).
@Suite(.timeLimit(.minutes(5)))
struct StoreTimeMeetingTests {
    private static let day = 86400.0

    /// The times of a run and of its connections, as they are stored.
    private struct Stored: Equatable {
        let run: [Double?]
        let connections: [[Double?]]

        init(_ time: TimedStore, run number: Int) async throws {
            run = try #require(await time.times("started, read_through, ended", of: "flow_run", where: "id = \(number)")
                .first)
            connections = try await time.times("first_seen, last_seen, end_time", of: "flow", where: "run = \(number)")
        }
    }

    /// Whether the minutes count each connection that is stored once.
    private func expectCountedOnce(_ time: TimedStore) async throws {
        let counted = try await time.number("SELECT sum(connections) FROM flow_minute")
        let stored = try await time.number("SELECT count(*) FROM flow")
        #expect(counted == stored)
    }

    // MARK: - Runs that settled

    /// The clock is five days behind. Someone sets it to just before an earlier run, and a few minutes later right.
    @Test func `a run that settled does not move, however the clock is set`() async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        let second = try await first.relaunched(after: 10 * Self.day)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 30)
        second.setWall(aheadBy: -5 * Self.day)
        let third = try await second.relaunched(after: Self.day)
        bench = await third.bench(3)
        try await third.pass(&bench, minutes: 2)
        let before = try await Stored(third, run: 2)
        #expect(before.connections.count == 1)

        let error = try #require(before.run[0]) - 60 - third.elapsed
        third.setWall(aheadBy: error)
        try await third.pass(&bench, minutes: 3)
        third.setWall(aheadBy: 0)
        try await third.pass(&bench, minutes: 13)
        #expect(try await Stored(third, run: 2) == before)
        #expect(try await third.settled() == [1, 1, 1])
        try await expectCountedOnce(third)

        // The price: the third start stays behind until it ends, and the next one is right.
        #expect(third.storeTime == third.elapsed + error)
        let fourth = try await third.relaunched(after: 60)
        #expect(fourth.storeTime == fourth.elapsed)
    }

    /// One run was stored six days ahead. Six days later a start stands just before it, with the clock some seconds
    /// behind, and is put right once it has come to where that run is. A run too short to settle, that saw nothing for
    /// a roll-up to count, stays there too: one after it did settle.
    @Test(arguments: [(90.0, false), (5400, false), (90, true)])
    func `one correction forward takes along no run from before a settled one`(
        seconds: Double,
        isShort: Bool
    ) async throws {
        let first = try await TimedStore.make(aheadBy: 6 * Self.day)
        var bench = await first.bench(isShort ? nil : 1)
        try await first.pass(&bench, minutes: isShort ? 5 : 20)
        first.setWall(aheadBy: 0)
        let second = try await first.relaunched(after: Self.day)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 20)
        second.setWall(aheadBy: -seconds)
        let third = try await second.relaunched(after: 6 * Self.day - 60 + seconds - second.elapsed)
        bench = await third.bench(3)
        try await third.pass(&bench, minutes: 8)
        let before = try await Stored(third, run: 1)
        third.setWall(aheadBy: 0)
        try await third.pass(&bench, minutes: 9)
        #expect(try await Stored(third, run: 1) == before)
        #expect(third.storeTime == third.elapsed - seconds)
        try await expectCountedOnce(third)
    }

    // MARK: - Runs that were counted

    /// A short run three days ahead never settled, but the jobs of a later start counted it, whether or not that start
    /// had a provider's run of its own. The next start is ahead of both and is put right after the clock has stood.
    @Test(arguments: [true, false])
    func `a run that was counted does not give way`(withRun: Bool) async throws {
        let first = try await TimedStore.make(aheadBy: 3 * Self.day)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        await bench.commit()
        first.setWall(aheadBy: 0)
        let second = try await first.relaunched(after: 60)
        #expect(second.storeTime == second.elapsed)
        if withRun {
            bench = await second.bench(2)
            try await second.pass(&bench, minutes: 20)
        } else {
            for _ in 0 ..< 20 {
                try await second.pass(minutes: 1)
                try await second.runJobs()
            }
        }
        try await expectCountedOnce(second)

        // Moved with the third start, the short run would still come after the second one.
        second.setWall(aheadBy: 2.5 * Self.day)
        let third = try await second.relaunched(after: 1.5 * Self.day)
        bench = await third.bench(3)
        try await third.pass(&bench, minutes: 11)
        let before = try await Stored(third, run: 1)
        third.setWall(aheadBy: 0)
        try await third.pass(&bench, minutes: 6)
        #expect(try await Stored(third, run: 1) == before)
        #expect(third.storeTime == third.elapsed + 2.5 * Self.day)
        try await expectCountedOnce(third)
    }

    /// Sight is opened again in the minute it was quit in, and the same app connects in it before and after. That the
    /// first of the two was counted says nothing of this start's own run.
    @Test func `a start is not held by what was counted in its first minute`() async throws {
        let first = try await TimedStore.make(after: 20)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 14)
        await bench.pass(50)
        await bench.appear(PipelineFlow(2, .app(10), at: first.elapsed))
        await bench.pass(10)
        await bench.commit()
        // Fifteen minutes after the start: its time is settled, and the first roll-up is made.
        try await first.pull()
        try await first.runJobs()
        try await expectCountedOnce(first)

        let second = try await first.relaunched(after: 5)
        let began = second.elapsed
        #expect(began == 925, "in the same minute")
        bench = await second.bench(3)
        try await second.pass(&bench, minutes: 2)
        second.setWall(aheadBy: 90)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed + 90)
        #expect(try await Stored(second, run: 2).run[0] == began + 90)
        try await expectCountedOnce(second)
    }

    // MARK: - Runs that neither settled nor were counted

    /// The clock is set, for two minutes, to the middle of a short run three days ahead.
    @Test func `an earlier run moves whole or not at all`() async throws {
        let first = try await TimedStore.make(aheadBy: 3 * Self.day)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        await bench.appear(PipelineFlow(2, .app(10), at: first.elapsed))
        try await first.pass(&bench, minutes: 5)
        first.setWall(aheadBy: 0)
        let second = try await first.relaunched(after: 60)
        bench = await second.bench(3)
        try await second.pass(&bench, minutes: 1)
        let before = try await Stored(second, run: 1)
        #expect(before.connections.count == 2)
        // The start would stand two minutes after the short run's.
        second.setWall(aheadBy: 3 * Self.day + 240 - second.elapsed)
        try await second.pass(&bench, minutes: 3)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 12)
        #expect(try await Stored(second, run: 1) == before)
        try await expectCountedOnce(second)
    }

    // MARK: - What gave way

    /// Twenty short runs with the right clock, and a start that is three hours behind for eleven minutes. After ten the
    /// clock is believed, and the runs give way. They come back with the corrections, half of the way first, to where
    /// they stood and no further.
    @Test func `what gave way moves with the start until its time is settled`() async throws {
        var time = try await TimedStore.make()
        for number in 1 ... 20 {
            if number > 1 {
                time = try await time.relaunched(after: 1200)
            }
            var bench = await time.bench(number)
            try await time.pass(&bench, minutes: 5)
        }
        // Until it is believed, the start stands right after the last run, so it is as late as Sight was off.
        time.setWall(aheadBy: -3 * 3600)
        time = try await time.relaunched(after: 1200)
        var bench = await time.bench(21)
        try await time.pass(&bench, minutes: 9)
        let (runs, connections, ends) = ("started, read_through, ended", "first_seen, last_seen", "end_time")
        let before = try await (
            time.times(runs, of: "flow_run"), time.times(connections, of: "flow"),
            time.times(ends, of: "flow", where: "end_time IS NOT NULL")
        )
        #expect(before.0.count == 21)
        try await time.pass(&bench, minutes: 2)
        #expect(time.storeTime == time.elapsed - 3 * 3600)
        let away = try #require(await time.times(runs, of: "flow_run")[0][0])
        #expect(away < -9000, "they gave way")

        time.setWall(aheadBy: -5400)
        try await time.pass(&bench, minutes: 1)
        #expect(try await time.times(runs, of: "flow_run")[0][0] == away + 5400)
        #expect(try await time.number("SELECT count(*) FROM flow_run AS a JOIN flow_run AS b ON b.id = a.id + 1 "
                + "WHERE b.started < a.read_through") == 0, "in the order they were in")

        time.setWall(aheadBy: 0)
        try await time.pass(&bench, minutes: 5)
        #expect(time.storeTime == time.elapsed)
        #expect(try await time.times(runs, of: "flow_run").prefix(20) == before.0.prefix(20))
        #expect(try await time.times(connections, of: "flow").prefix(20) == before.1.prefix(20))
        // The last of them was still open, so this start found it gone, at its own time.
        #expect(try await time.times(ends, of: "flow", where: "end_time IS NOT NULL")
            == before.2.prefix(19) + [[time.elapsed - 17 * 60]])
        #expect(try await time.settled() == Array(repeating: 0, count: 20) + [1])
        try await expectCountedOnce(time)
    }

    // MARK: - After a crash

    /// How far a run was read is never past a connection that is still held, so what was stored after that one lies
    /// later. The next start, whose clock is behind, begins after all of it.
    @Test func `what a crash left past the end of its run is not taken along`() async throws {
        let first = try await TimedStore.make()
        // Nobody can say yet whose the second program is, so a connection of its is held.
        var (app, slow) = (PipelineProgram.app(10), PipelineProgram.app(11, "Slow"))
        slow.knownAt = nil
        var bench = StoreBench(first.store, [app, slow], at: 0, by: first)
        await bench.subscribe([PipelineFlow(1, app)])
        try await first.pass(&bench, minutes: 20)
        await bench.appear(PipelineFlow(2, slow, at: first.elapsed))
        await bench.pass(5)
        await bench.appear(PipelineFlow(3, app, at: first.elapsed))
        await bench.pass(5)
        await bench.commit()
        try await first.runJobs()
        let before = try await Stored(first, run: 1)
        let (read, last) = try (#require(before.run[1]), #require(before.connections.last?[0]))
        #expect(last > read, "a connection that was seen after the run was read")

        first.setWall(aheadBy: -5400)
        let second = try await first.relaunched(after: 5)
        #expect(try #require(second.storeTime) > last)
        bench = await second.bench(4)
        try await second.pass(&bench, minutes: 2)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed)
        let after = try await Stored(second, run: 1)
        #expect(after.connections.map(\.first) == before.connections.map(\.first))
        try await expectCountedOnce(second)
    }
}
