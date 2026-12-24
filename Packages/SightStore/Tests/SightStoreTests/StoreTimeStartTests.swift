// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightFlows
@testable import SightStore
import Testing

/// What a start of Sight does with store time where the start before it stored connections (store.md §7).
@Suite(.timeLimit(.minutes(25)))
struct StoreTimeStartTests {
    // MARK: - Runs whose time was settled

    /// No reading was stored, so nothing but the connections says that Sight ran.
    @Test func `a start with the clock behind carries on after what the last run stored`() async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        first.setWall(aheadBy: -600)
        let second = try await first.relaunched(after: 5)
        let read = try #require(await first.times("read_through", of: "flow_run")[0][0])
        #expect(read >= 1195)
        #expect(try #require(second.storeTime) > read)

        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 20)
        #expect(try #require(second.storeTime) > read + 1199, "and it goes on from there")
        let runs = try await second.times("started, read_through", of: "flow_run")
        #expect(runs.count == 2)
        #expect(try #require(runs[1][0]) > read, "no run stands on another")
        #expect(second.flows.database.time.life?.moved == 0)
    }

    /// The last step of the clock was saved up to a minute before the last batch.
    @Test func `what was stored after the last step counts too`() async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        for _ in 0 ..< 9 {
            await bench.pass(5)
            await bench.endLook()
        }
        await bench.commit()
        let read = try #require(await first.times("read_through", of: "flow_run")[0][0])
        #expect(read > 1240)
        // Later than the last step, earlier than the last batch.
        first.setWall(aheadBy: -35)
        let second = try await first.relaunched(after: 1)
        #expect(try #require(second.storeTime) > read)
        #expect(try #require(second.storeTime) < read + 0.01)
    }

    @Test func `a correction that would land on an earlier run is not followed`() async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        first.setWall(aheadBy: 3600)
        let second = try await first.relaunched(after: 60)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 3)
        #expect(second.storeTime == second.elapsed + 3600)
        // The start would be half a minute before the end of the run before it, though the present is after it.
        second.setWall(aheadBy: -90)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed + 3600)
        #expect(second.flows.database.time.life?.moved == 0)
        // Here it would not.
        let third = try await second.relaunched(after: 60)
        #expect(third.flows.database.time.life?.isSettled == false)
        let started = try await second.times("started", of: "flow_run").compactMap(\.first)
        #expect(started == [0, 1260 + 3600])
    }

    /// The flows are kept for thirty days, and the readings of the fifteen-minute tier for a day more.
    @Test(arguments: [(29.9, true), (30.2, false)])
    func `store time does not go back past what the connections are kept for`(days: Double, goes: Bool) async throws {
        let time = try await TimedStore.make()
        try await time.flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE flow_progress SET retention_reference = ?",
                arguments: [Made.time(0).stored]
            )
        }
        time.setWall(aheadBy: -days * 86400)
        try await time.pass(minutes: 1)
        #expect(time.storeTime == (goes ? 60 - days * 86400 : 60))
    }

    // MARK: - Runs whose time never settled

    /// Sight ran five minutes with the clock an hour ahead and ended. Nothing is known then of how wrong the clock
    /// was. Vitals had stored nothing, so before there were connections the next start took the right clock.
    @Test(arguments: [0.0, 240])
    func `a short run with the clock ahead moves before the next one, once the clock has stood`(
        wrongFor seconds: Double
    ) async throws {
        let first = try await TimedStore.make(aheadBy: 3600)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        #expect(first.storeTime == 3900)

        // The next one is right from its start, or put right in its fourth minute.
        if seconds == 0 {
            first.setWall(aheadBy: 0)
        }
        let second = try await first.relaunched(after: 60)
        #expect(try #require(second.storeTime) > 3895, "it carries on for now")
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: Int(seconds) / 60)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 9 - Int(seconds) / 60)
        #expect(try #require(second.storeTime) > second.elapsed + 3500)
        try await second.pass(&bench, minutes: 1)
        #expect(second.storeTime == second.elapsed)

        let runs = try await second.times("started, read_through", of: "flow_run")
        #expect(try abs(#require(runs[1][0]) - 360) <= 0.5, "the second run stands where it was")
        #expect(try #require(runs[0][1]) <= #require(runs[1][0]), "and the first before it")
        #expect(try #require(runs[0][1]) > 290)
        try await second.pass(&bench, minutes: 6)
        try await expectNothingAhead(second)
        #expect(try await second.settled() == [0, 1], "only the second is known to be right")
        #expect(second.flows.database.storeTime?.isSettled == true)
    }

    /// Further ahead than the two days it does not stand in the way of the right clock, which the next start takes at
    /// once. What the short run stored stays ahead, as the readings of a longer one do.
    @Test func `a short run with the clock far ahead stays there`() async throws {
        let first = try await TimedStore.make(aheadBy: 10 * 86400)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        let before = try await first.times("started, read_through", of: "flow_run")
        first.setWall(aheadBy: 0)
        let second = try await first.relaunched(after: 60)
        #expect(second.storeTime == 360)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 16)
        #expect(second.storeTime == second.elapsed)
        #expect(second.flows.database.time.life?.moved == 0)
        let runs = try await second.times("started, read_through", of: "flow_run")
        #expect(runs.count == 2)
        #expect(runs[0][0] == 360)
        #expect(runs[1] == before[0])
        #expect(try await second.settled() == [0, 1])
    }

    /// Two starts with the clock far ahead, the second further than the first, and put right. The first is not in the
    /// way of the right clock, so it stays, whenever that comes.
    @Test(arguments: [2, 11])
    func `a correction moves no earlier run that is not in its way`(afterMinutes minutes: Int) async throws {
        let first = try await TimedStore.make(aheadBy: 9 * 86400)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        first.setWall(aheadBy: 10 * 86400)
        let second = try await first.relaunched(after: 60)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: minutes)
        let before = try await second.times("started, read_through, ended", of: "flow_run")
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 1)
        #expect(second.storeTime == second.elapsed)
        let after = try await second.times("started, read_through, ended", of: "flow_run")
        #expect(after.count == 2)
        #expect(after[0][0] == 360)
        #expect(after[1] == before[0])
    }

    /// A short run, then one that was long enough to settle, both ten hours ahead. The next start has the right clock,
    /// but what is settled never moves, so it carries on, as after a long run alone.
    @Test func `a settled run between holds the earlier ones too`() async throws {
        let first = try await TimedStore.make(aheadBy: 36000)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        let second = try await first.relaunched(after: 60)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 20)
        #expect(try await second.settled() == [0, 1])
        second.setWall(aheadBy: 0)
        let third = try await second.relaunched(after: 60)
        let before = try await third.times("started, read_through", of: "flow_run")
        bench = await third.bench(3)
        try await third.pass(&bench, minutes: 20)
        #expect(try #require(third.storeTime) > third.elapsed + 35900)
        #expect(third.flows.database.time.life?.moved == 0)
        #expect(try await third.times("started, read_through", of: "flow_run").prefix(2) == before[...])
    }

    @Test func `several short runs with the clock ahead keep their order`() async throws {
        var time = try await TimedStore.make(aheadBy: 86400)
        for number in 1 ... 3 {
            var bench = await time.bench(number)
            try await time.pass(&bench, minutes: 4)
            time = try await time.relaunched(after: 10)
        }
        let before = try await time.times("started, read_through, ended", of: "flow_run")
        time.setWall(aheadBy: 0)
        var bench = await time.bench(4)
        try await time.pass(&bench, minutes: 16)
        #expect(time.storeTime == time.elapsed)
        let after = try await time.times("started, read_through, ended", of: "flow_run")
        #expect(after.count == 4)
        for (old, new) in zip(before, after) {
            #expect(try #require(new[0]) - #require(old[0]) == -86400)
            #expect(try #require(new[1]) - #require(old[1]) == -86400)
        }
        try await expectNothingAhead(time)
        #expect(try await time.settled() == [0, 0, 0, 1])
    }

    /// The short run had the right clock, and the next start does not: it is behind, and is put right. A day behind, it
    /// carries on from the first. Ten days behind, it begins where nothing is stored, before the first: the gap between
    /// the two has no length then, and none is given to it later.
    @Test(arguments: [1.0, 10], [true, false])
    func `a short run with the right clock stays where it is`(daysBehind days: Double, quits: Bool) async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        if quits {
            _ = await bench.quit()
        }
        let before = try await first.times("started, read_through", of: "flow_run")[0]
        first.setWall(aheadBy: -days * 86400)
        let second = try await first.relaunched(after: 7200)
        #expect(try abs(#require(second.storeTime) - (days == 1 ? 300 : 7500 - days * 86400)) < 0.01)
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 5)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 12)
        #expect(second.storeTime == second.elapsed)

        let runs = try await second.times("started, read_through", of: "flow_run")
        #expect(runs[0] == before)
        #expect(try abs(#require(runs[1][0]) - 7500) <= 0.5)
        let flows = try await second.times("first_seen, last_seen", of: "flow")
        #expect(flows[0] == before)
        #expect(flows[1][0] == runs[1][0])
        // Sight was not running from the end of the first run to where the second one stands now.
        let gaps = try await second.times("start, finish", of: "flow_gap", where: "stream = 0")
        #expect(gaps == [[before[1], days == 1 ? runs[1][0] : before[1]]])
    }

    // MARK: - A run cut off

    /// Sight ends at once after the pull that followed a correction. Nothing is owed: the next start finds what is
    /// stored as if the clock had been right, and moves nothing.
    @Test(arguments: [3600.0, -3600])
    func `a run that ends right after a correction leaves nothing to do`(ahead: Double) async throws {
        var stored: [StoredFlows] = []
        for error in [0, ahead] {
            let first = try await TimedStore.make(aheadBy: error)
            var bench = await first.bench(1)
            try await first.pass(&bench, minutes: 3)
            first.setWall(aheadBy: 0)
            try await first.pass(&bench, minutes: 1)
            try await stored.append(StoredFlows(first.flows.database))
            let second = try await first.relaunched(after: 30)
            #expect(second.storeTime == second.elapsed)
            bench = await second.bench(2)
            try await second.pass(&bench, minutes: 16)
            #expect(second.flows.database.time.life?.moved == 0)
            try await stored.append(StoredFlows(first.flows.database))
        }
        #expect(stored[2].differences(from: stored[0]) == [])
        #expect(stored[3].differences(from: stored[1]) == [])
    }

    private func expectNothingAhead(_ time: TimedStore) async throws {
        for table in ["flow", "actor", "contact", "destination"] {
            let last = try #require(await time.times("max(last_seen)", of: table)[0][0])
            #expect(last <= time.elapsed, "\(table)")
        }
        #expect(try #require(await time.times("max(finish)", of: "flow_gap")[0][0]) <= time.elapsed)
        #expect(try #require(await time.times("max(minute)", of: "flow_coverage")[0][0]) <= time.elapsed)
        #expect(try #require(await time.times("max(minute)", of: "flow_minute")[0][0]) <= time.elapsed)
    }
}

extension TimedStore {
    /// Whether the time of each run is known to be settled, in the order they were begun.
    func settled() async throws -> [Int] {
        try await flows.pool.read { try Int.fetchAll($0, sql: "SELECT offset_settled FROM flow_run ORDER BY id") }
    }
}
