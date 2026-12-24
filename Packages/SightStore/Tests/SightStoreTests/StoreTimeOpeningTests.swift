// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
@testable import SightStore
import Testing

/// Opening the database can take minutes, and the clocks take their first step after it. When Sight started is told
/// back from there, and moves with a correction like everything else of the start (store.md §7).
@Suite(.timeLimit(.minutes(25)))
struct StoreTimeOpeningTests {
    /// The gaps of the connections, each with its two times: those in which Sight was not running, and those in which
    /// it was not looking yet.
    private struct Gaps: Equatable, CustomStringConvertible {
        let notRunning: [[Double?]]
        let notLooking: [[Double?]]

        init(notRunning: [[Double?]], notLooking: [[Double?]]) {
            (self.notRunning, self.notLooking) = (notRunning, notLooking)
        }

        init(_ time: TimedStore) async throws {
            notRunning = try await time.times("start, finish", of: "flow_gap", where: "stream = 0 AND reason = 0")
            notLooking = try await time.times("start, finish", of: "flow_gap", where: "stream = 0 AND reason = 5")
        }

        var description: String {
            let seconds = { (gaps: [[Double?]]) in gaps.map { $0.map { $0 ?? -1 } } }
            return "not running \(seconds(notRunning)), not looking \(seconds(notLooking))"
        }
    }

    /// Sight ran for some minutes with the right clock, and stopped.
    private func stopped(after minutes: Int = 20) async throws -> TimedStore {
        let first = try await TimedStore.make()
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: minutes)
        await bench.commit()
        #expect(try await first.times("read_through", of: "flow_run") == [[Double(minutes) * 60]])
        return first
    }

    @Test(arguments: [(240.0, true), (4, false)])
    func `a start that is slow to open its database says when it began to look`(
        opening: Double,
        isTold: Bool
    ) async throws {
        let second = try await stopped().relaunched(after: 3600, opening: opening)
        var bench = await second.bench(2)
        try await second.pass(&bench, minutes: 1)
        let looked = 4800 + opening
        #expect(try await Gaps(second) == Gaps(
            notRunning: [[1200, isTold ? 4800 : looked]], notLooking: isTold ? [[4800, looked]] : []
        ))
    }

    /// The clock was wrong while Sight started, by less than it was off, and is right some minutes later.
    @Test(arguments: [-1800.0, 1800])
    func `when it started moves with a correction`(error: Double) async throws {
        let first = try await stopped()
        first.setWall(aheadBy: error)
        let second = try await first.relaunched(after: 3600, opening: 240)
        var bench = await second.bench(2)
        try await second.pass(&bench, minutes: 2)
        #expect(try await Gaps(second) == Gaps(
            notRunning: [[1200, 4800 + error]], notLooking: [[4800 + error, 5040 + error]]
        ))
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed)
        #expect(try await Gaps(second) == Gaps(notRunning: [[1200, 4800]], notLooking: [[4800, 5040]]))
    }

    /// The clock was set back while Sight was off, so store time carries on from the last run, and the minutes in which
    /// the database was opened would lie in that run. They are not told of: store time did not go by in them.
    @Test func `a start reaches back over nothing that is stored`() async throws {
        let first = try await stopped(after: 5)
        let before = try await first.times("first_seen", of: "flow")
        first.setWall(aheadBy: -1000)
        let second = try await first.relaunched(after: 60, opening: 240)
        #expect(try abs(#require(second.storeTime) - 300) < 0.1)
        var bench = await second.bench(2)
        try await second.pass(&bench, minutes: 2)
        #expect(try await Gaps(second).notLooking.isEmpty)
        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 14)
        #expect(second.storeTime == second.elapsed)
        #expect(try await second.times("first_seen", of: "flow", where: "run = 1") == before)
        #expect(try await second.times("started, read_through, ended", of: "flow_run", where: "id = 1")
            == [[0, 300, 300]])
    }
}
