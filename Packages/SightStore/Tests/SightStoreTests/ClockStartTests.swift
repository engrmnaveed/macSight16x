// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// Every start of the store decides by the start rule, whether the Mac restarted or only the app (store.md §7).
struct ClockStartTests {
    static let day: TimeInterval = 86400
    static let year: TimeInterval = 365 * 86400

    /// Opens the store again and runs a sampler for a while, pulling every ten minutes. Set the clocks first.
    static func run(
        _ fixture: StoreFixture,
        metrics: [MetricID],
        for duration: TimeInterval,
        value: @escaping @Sendable (Int, TimeInterval) -> Observed<Double> = GeneratedProvider.sawtooth
    ) async throws -> MetricsStore {
        let store = try await fixture.reopened()
        let sampler = GeneratedProvider(clock: fixture.clock, metrics: metrics, interval: 30, value: value)
        let end = fixture.clock.now().monotonic + duration
        while fixture.clock.now().monotonic < end {
            fixture.clock.advance(by: 600)
            try await store.pull(from: sampler)
        }
        return store
    }

    /// Store time, the skew, and the newest minute written.
    struct Reached {
        let time: Double?
        let skew: Double
        let newest: Int64?
    }

    static func reached(_ store: MetricsStore) async throws -> Reached {
        let progress = try await store.loadedProgress()
        let newest = try await store.database.pool.read { connection in
            try Int64.fetchOne(
                connection,
                sql: "SELECT max(start) FROM (SELECT start FROM metric_1m_recent UNION ALL SELECT start FROM metric_1m)"
            )
        }
        return Reached(time: progress.clock.lastStoreTime, skew: progress.clock.skew, newest: newest)
    }

    /// The reviewer's case: the app starts again ten days later, after a restart, at a longer uptime than at its last
    /// pull, with the clock right. Store time takes the wall clock, and earlier history reads at its true times.
    @Test func `a restart ten days later at a longer uptime takes the right clock`() async throws {
        let (fixture, provider) = try await ClockJumpTests.settled()
        let before = try await ClockJumpTests.rows(fixture)
        let uptime = fixture.clock.now().monotonic + 3600
        await fixture.store.close()
        fixture.clock.restartMonotonic(at: uptime)
        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(10 * Self.day))
        let store = try await Self.run(fixture, metrics: provider.metrics, for: 3 * 3600)

        let reached = try await Self.reached(store)
        #expect(reached.time == fixture.clock.wall.timeIntervalSince1970, "store time is the wall clock")
        #expect(reached.skew == 0)
        #expect(reached.newest.map { fixture.clock.wall.timeIntervalSince1970 - Double($0) < 180 } == true)
        let after = try await ClockJumpTests.rows(store)
        #expect(ClockJumpTests.stillDue(before.coarse, at: fixture.clock.wall).isSubset(of: after.coarse))
        let firstDay = DateInterval(start: StoreFixture.at(Self.day), duration: Self.day)
        let earlier = try await store.history(of: provider.metrics, in: firstDay, resolution: .quarterHour)
        #expect(earlier.values.allSatisfy { $0.buckets.allSatisfy { $0.summary != nil } }, "at its true times")
    }

    /// The app is relaunched ten minutes later in the same boot with the clock right: store time takes it, the quarter
    /// hour after the start writes nothing, and the readings of that quarter hour are taken afterwards.
    @Test func `a relaunch with the clock right takes it and loses nothing`() async throws {
        let (fixture, provider) = try await ClockJumpTests.settled()
        let before = try await ClockJumpTests.rows(fixture)
        await fixture.store.close()
        fixture.clock.advance(by: 600)
        let relaunchedAt = fixture.clock.wall
        let store = try await Self.run(fixture, metrics: provider.metrics, for: 3 * 3600)

        let reached = try await Self.reached(store)
        #expect(reached.time == fixture.clock.wall.timeIntervalSince1970)
        #expect(reached.skew == 0)
        let after = try await ClockJumpTests.rows(store)
        #expect(before.coarse.isSubset(of: after.coarse))
        #expect(ClockJumpTests.stillDue(before.minutes, at: fixture.clock.wall).isSubset(of: after.minutes))
        let since = DateInterval(start: relaunchedAt.addingTimeInterval(60), duration: 2 * 3600)
        let taken = try await store.history(of: provider.metrics, in: since, resolution: .minute)
        #expect(taken.values.allSatisfy { $0.buckets.allSatisfy { $0.summary != nil } }, "nothing was lost")
    }

    /// The clock was set a year ahead while the app ran, and not corrected. Store time stayed right until the app was
    /// relaunched; that start takes the clock as it is, so readings are stamped a year ahead from then (residue 1).
    @Test func `a relaunch after the clock was set ahead takes it from then`() async throws {
        let (fixture, provider) = try await ClockJumpTests.settled()
        let trueTime = fixture.clock.wall
        fixture.clock.setWall(trueTime.addingTimeInterval(Self.year))
        try await fixture.simulate(provider, for: 1800)
        let during = try await Self.reached(fixture.store)
        #expect(during.time == trueTime.timeIntervalSince1970 + 1800, "the running store kept its time")
        let before = try await ClockJumpTests.rows(fixture)
        await fixture.store.close()
        fixture.clock.advance(by: 600)
        let store = try await Self.run(fixture, metrics: provider.metrics, for: 3 * 3600)

        let reached = try await Self.reached(store)
        #expect(reached.time == fixture.clock.wall.timeIntervalSince1970, "taken at the start")
        #expect(reached.newest.map { fixture.clock.wall.timeIntervalSince1970 - Double($0) < 180 } == true)
        let after = try await ClockJumpTests.rows(store)
        let due = ClockJumpTests.stillDue(before.coarse, at: trueTime.addingTimeInterval(2 * Self.day))
        #expect(due.isSubset(of: after.coarse), "retention moved at most two days")
    }

    /// The clock was set three days back while the app ran. At the relaunch it is behind the last store time, over
    /// stored history, so store time carries on from its last value and nothing is overwritten.
    @Test func `a relaunch after the clock was set back carries on`() async throws {
        let (fixture, provider) = try await ClockJumpTests.settled()
        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(-3 * Self.day))
        try await fixture.simulate(provider, for: 1800)
        let before = try await ClockJumpTests.rows(fixture)
        let lastTime = try #require(try await Self.reached(fixture.store).time)
        await fixture.store.close()
        fixture.clock.advance(by: 600)
        let store = try await Self.run(fixture, metrics: provider.metrics, for: 3 * 3600)

        // The start takes the last store time as it was, then eighteen pulls ten minutes apart follow it: the time
        // the app was not running is not added, so store time is twenty minutes behind where it would have been.
        let reached = try await Self.reached(store)
        #expect(reached.time == lastTime + 17 * 600, "on from the last store time")
        #expect(reached.skew == -3 * Self.day + 1200)
        let after = try await ClockJumpTests.rows(store)
        #expect(before.minutes.isSubset(of: after.minutes), "no minute was overwritten")
        #expect(before.coarse.isSubset(of: after.coarse))
        #expect(after.minutes.subtracting(before.minutes).allSatisfy { $0.start >= Int64(lastTime) - 60 })
        let recorded = try await store.recordedThrough()
        #expect(recorded.map { abs($0.timeIntervalSince(fixture.clock.wall)) < 700 } == true, "read in wall time")
    }

    /// The app ran a day with the clock a year ahead, so a day of buckets a year ahead was made from those readings.
    /// The clock was set right. A year later the real readings of that day arrive: the minutes and the buckets made
    /// from them are replaced by the newer readings (residue 2).
    @Test func `a year later the real readings replace the buckets made ahead`() async throws {
        let (fixture, provider) = try await ClockJumpTests.settled()
        let trueTime = fixture.clock.wall
        await fixture.store.close()
        fixture.clock.advance(by: 600)
        fixture.clock.setWall(trueTime.addingTimeInterval(600 + Self.year))
        let aheadDay = Int64(fixture.clock.wall.timeIntervalSince1970) / 86400 * 86400
        let ahead = try await Self.run(fixture, metrics: provider.metrics, for: 30 * 3600)
        await ahead.close()

        fixture.clock.advance(by: 600)
        fixture.clock.setWall(trueTime.addingTimeInterval(31 * 3600 + 1200))
        let right = try await Self.run(fixture, metrics: provider.metrics, for: 3600)
        let corrected = try await Self.reached(right)
        #expect(corrected.time == fixture.clock.wall.timeIntervalSince1970, "the right clock was taken")
        await right.close()

        fixture.clock.advance(by: 600)
        fixture.clock.setWall(Date(timeIntervalSince1970: TimeInterval(aheadDay) - 3600))
        let real = try await Self.run(fixture, metrics: provider.metrics, for: 30 * 3600) { _, _ in .known(42) }
        let buckets = try await real.database.pool.read { connection in
            let row = try Row.fetchOne(
                connection,
                sql: "SELECT count(*), min(mean), max(mean) FROM metric_15m WHERE start >= ? AND start < ?",
                arguments: [aheadDay + 4 * 3600, aheadDay + 20 * 3600]
            )
            let count: Int? = row?[0]
            let lowest: Double? = row?[1]
            let highest: Double? = row?[2]
            return (count, lowest, highest)
        }
        #expect(buckets.0 == 2 * 64)
        #expect(buckets.1 == 42 && buckets.2 == 42, "the buckets hold the real readings")
    }
}
