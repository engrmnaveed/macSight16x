// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Sight starts with a wrong clock, writes what the pipeline sees at once, and the clock is put right within the first
/// quarter of an hour: what is stored then is what it would be, had the clock been right all along (store.md §7).
@Suite(.timeLimit(.minutes(25)))
struct StoreTimeCorrectionTests {
    /// How far the wall clock is ahead from a second on, in seconds. From second 0 there is one.
    typealias Errors = [(from: Double, ahead: Double)]

    /// A made-up afternoon with those errors, a pull each minute, and the jobs called as the app calls them. It is
    /// over a while after the time is settled.
    private static func afternoon(_ seed: UInt64, _ errors: Errors) async throws -> StoredFlows {
        let time = try await TimedStore.make(aheadBy: errors[0].ahead)
        var (left, pulls) = (errors.dropFirst(), 0)
        var afternoon = PipelineAfternoon(seed: seed, by: time) { now in
            while let error = left.first, error.from <= now {
                time.setWall(aheadBy: error.ahead)
                left.removeFirst()
            }
            guard Int(now) / 60 > pulls else { return }
            pulls = Int(now) / 60
            try await time.pull()
            try await time.runJobs()
        }
        try await afternoon.run(over: time.store, time.flows)
        #expect(afternoon.refused == 0)
        #expect(afternoon.failed == 0)
        try await time.pass(minutes: 2)
        #expect(time.flows.database.storeTime?.isSettled == true)
        #expect(abs((time.storeTime ?? 0) - time.elapsed) < 0.001, "the store's time is right")
        try await time.runJobs()
        let broken = try await time.flows.pool.read { connection in
            try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
        }
        #expect(broken == 0)
        #expect(try #require(await time.number("SELECT count(exit_time) FROM process")) > 0)
        return try await StoredFlows(time.flows.database)
    }

    private static let year = 365.0 * 86400

    @Test(.serialized, arguments: [
        [(0, 3600), (200, 0)],
        [(0, -3600), (200, 0)],
        [(0, year), (440, 0)],
        [(0, 7200), (100, 1800), (400, 0)],
        [(0, -600), (130, 1200), (650, 0)],
        [(0, 60), (20, 0)],
    ] as [Errors], UInt64(0) ..< 4)
    func `an afternoon with a corrected clock is stored as one with a right one`(
        errors: Errors,
        seed: UInt64
    ) async throws {
        let right = try await Self.afternoon(seed, [(0, 0)])
        let corrected = try await Self.afternoon(seed, errors)
        #expect(corrected.differences(from: right) == [])
        #expect(right.count("flow") > 50 && right.count("flow_minute") > 20 && right.count("flow_coverage") > 10)
    }

    /// Where the clock was wrong by no whole number of seconds or minutes, times are half a second off at most, and a
    /// minute of coverage stands next to one that a right clock gives.
    @Test(arguments: [7.4, -91.7, 86400.5], UInt64(4) ..< 6)
    func `a correction by any number of seconds moves every time by almost as much`(
        ahead: Double,
        seed: UInt64
    ) async throws {
        let right = try await Self.afternoon(seed, [(0, 0)])
        let corrected = try await Self.afternoon(seed, [(0, ahead), (300, 0)])
        #expect(corrected.differences(from: right, seconds: 0.501, but: ["flow_minute", "flow_coverage"]) == [])
        for (some, others) in [(right.coverage, corrected.coverage), (corrected.coverage, right.coverage)] {
            #expect(!some.isEmpty)
            #expect(some.allSatisfy { minute in
                [-60, 0, 60].contains { others.contains([minute[0], minute[1] + $0]) }
            })
        }
    }
}
