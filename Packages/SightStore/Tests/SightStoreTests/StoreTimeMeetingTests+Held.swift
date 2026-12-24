// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Two states in which no correction of the clock is followed, since it could tear a run of an earlier start in two.
extension StoreTimeMeetingTests {
    private static let day = 86400.0

    // MARK: - A start in the middle of an earlier run

    /// A run of ten minutes with the right clock sees a connection each minute, and does not settle. The next start is
    /// five days behind, and its clock is set forward to the middle of that run. What it writes from then on cannot be
    /// told by its time from what the run wrote. After ten minutes the clock goes back by three seconds, which is where
    /// a run that is not settled gives way, and then it is right.
    @Test func `a run that a start stands in the middle of does not give way`() async throws {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        for number in 2 ... 10 {
            try await first.pass(&bench, minutes: 1)
            await bench.appear(PipelineFlow(number, .app(10), at: first.elapsed))
        }
        try await first.pass(&bench, minutes: 1)
        await bench.commit()
        let before = try await Self.stored(first)
        #expect(before.connections.count == 10)

        first.setWall(aheadBy: -5 * Self.day)
        let second = try await first.relaunched(after: 60)
        bench = await second.bench(11)
        try await second.pass(&bench, minutes: 2)
        #expect(second.storeTime == second.elapsed - 5 * Self.day)
        let behind = 290 + 120 - second.elapsed
        second.setWall(aheadBy: behind)
        try await second.pass(&bench, minutes: 9)
        #expect(try await second.times("started", of: "flow_run", where: "id = 2") == [[290]])
        second.setWall(aheadBy: behind - 3)
        try await second.pass(&bench, minutes: 1)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 4)
        #expect(try await Self.stored(second) == before)
        // The price: this start stays behind for as long as it runs.
        #expect(second.storeTime == second.elapsed + behind)
    }

    /// The first run as it is stored, and when each of its connections was first seen.
    private struct FirstRun: Equatable {
        let run: [[Double?]]
        let connections: [[Double?]]
    }

    private static func stored(_ time: TimedStore) async throws -> FirstRun {
        try await FirstRun(
            run: time.times("started, read_through", of: "flow_run", where: "id = 1"),
            connections: time.times("first_seen", of: "flow", where: "run = 1")
        )
    }

    // MARK: - A pipeline that has not opened

    /// The last start was cut off, and this one's pipeline does not open: the store has still to clear, and the disk
    /// has no room. The pulls go on without it. Nobody has said yet when the last run ended, so its connections could
    /// be taken for this start's. The clock is five days behind, then right to some seconds, and then right. That is
    /// followed once the pipeline has opened, or not at all where a quarter of an hour is over by then.
    @Test(arguments: [(8, true), (16, false)])
    func `no correction is followed before what the last start left is ended`(
        minutes: Int,
        isInTime: Bool
    ) async throws {
        let first = try await cutOff()
        first.setWall(aheadBy: -5 * Self.day)
        let second = try await first.relaunched(after: 4)
        try await second.pass(minutes: 2)
        second.setWall(aheadBy: -12)
        try await second.pass(minutes: 2)
        #expect(second.storeTime == second.elapsed - 5 * Self.day)
        second.setWall(aheadBy: 0)
        try await second.pass(minutes: minutes - 4)
        #expect(second.storeTime == second.elapsed - 5 * Self.day)
        #expect(try await Self.left(second) == Self.left)

        var bench = await second.bench(5)
        try await second.pass(&bench, minutes: 18 - minutes)
        #expect(second.storeTime == second.elapsed - (isInTime ? 0 : 5 * Self.day))
        #expect(try await second.times("ended", of: "flow_run", where: "id = 1") == [[898]])
        #expect(try await Self.left(second) == Self.left)
        try await expectCountedOnce(second)
    }

    /// Only a provider's last run from before a start says that. One from before that run that never got an end would
    /// hold every correction for as long as it is kept, which is a year.
    @Test(arguments: [(1, true), (2, false)])
    func `a run without an end that another came after holds nothing`(run: Int, isFollowed: Bool) async throws {
        var time = try await TimedStore.make()
        for start in 1 ... 2 {
            var bench = await time.bench(start)
            try await time.pass(&bench, minutes: 2)
            await bench.commit()
            time.setWall(aheadBy: start == 2 ? -5 * Self.day : 0)
            time = try await time.relaunched(after: 60)
        }
        var bench = await time.bench(3)
        try await time.pass(&bench, minutes: 2)
        try await time.flows.pool.write {
            try $0.execute(sql: "UPDATE flow_run SET ended = NULL WHERE id = ?", arguments: [run])
        }
        time.setWall(aheadBy: 0)
        try await time.pass(&bench, minutes: 2)
        #expect(time.storeTime == time.elapsed - (isFollowed ? 0 : 5 * Self.day))
    }

    /// The last start read two providers, and was cut off. A later run says nothing of an earlier one of the other
    /// provider's, whose end nobody has said.
    @Test(arguments: [(ConnectionProviderID.sampling, true), (.contentFilter, false)])
    func `only a later run of the same provider says that a run was left`(
        later: ConnectionProviderID,
        isFollowed: Bool
    ) async throws {
        let first = try await cutOff()
        let last = try FlowRun(
            capabilities: later == .sampling ? .sampling : .contentFilter(watchOnly: true),
            started: Made.time(first.elapsed),
            streamOffset: 0,
            offsetSettled: true
        )
        let id = try await first.store.openRun(last)
        let ended = Made.time(first.elapsed + 1)
        try await first.store.write(FlowBatch(runs: [
            FlowRunProgress(run: id, of: last, readThrough: ended, latestLook: nil, ended: ended),
        ]))
        first.setWall(aheadBy: -5 * Self.day)
        let second = try await first.relaunched(after: 60)
        try await second.pass(minutes: 2)
        second.setWall(aheadBy: 0)
        try await second.pass(minutes: 2)
        #expect(second.storeTime == second.elapsed - (isFollowed ? 0 : 5 * Self.day))
    }
}
