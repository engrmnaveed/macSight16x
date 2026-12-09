// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import SightVitals
import Testing

/// No row recorded before a change of the wall clock is deleted because of it, in either direction, whatever its
/// size and however long it lasts; the jobs carry on; the size stays within budget (condition 1 of the M1-09 review).
struct ClockJumpTests {
    static let day: TimeInterval = 86400
    static let year: TimeInterval = 365 * 86400

    /// Three days of history, with sealing, downsampling and retention running.
    static func settled() async throws -> (StoreFixture, GeneratedProvider) {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(2), interval: 30)
        try await fixture.simulate(provider, for: 3 * Self.day + 3 * 3600)
        return (fixture, provider)
    }

    /// A row of a tier: its series and start, and its values as text.
    struct Kept: Hashable {
        let series: Int64
        let start: Int64
        /// How many minutes the row's bucket holds: 1, 15 or 60.
        let minutes: Int64
        let values: String
    }

    /// The rows ordinary retention still keeps at a time: a row it may have deleted is not a loss.
    static func stillDue(_ rows: Set<Kept>, at time: Date) -> Set<Kept> {
        let now = Int64(time.timeIntervalSince1970)
        return rows.filter { row in
            let kept: Int64 = switch row.minutes {
            case 1: 2 * 86400
            case 15: 31 * 86400
            default: 365 * 86400
            }
            return row.start >= now - kept + 86400
        }
    }

    /// The rows of every tier. A minute reads the same whichever minute table holds it.
    static func rows(_ fixture: StoreFixture) async throws -> (minutes: Set<Kept>, coarse: Set<Kept>) {
        try await rows(fixture.store)
    }

    static func rows(_ store: MetricsStore) async throws -> (minutes: Set<Kept>, coarse: Set<Kept>) {
        try await store.database.pool.read { connection in
            func kept(_ sql: String) throws -> Set<Kept> {
                try Set(Row.fetchAll(connection, sql: sql).map { row in
                    Kept(series: row[0], start: row[1], minutes: row[8], values: row.description)
                })
            }
            let columns = "series, start, mean, lowest, highest, latest"
            let minutes = try kept("SELECT " + columns + ", readings, unknown, 1 FROM metric_1m")
                .union(kept("SELECT " + columns + ", readings, unknown, 1 FROM metric_1m_recent"))
            let coarse = try kept("SELECT " + columns + ", minutes, unknown_minutes, 15 FROM metric_15m")
                .union(kept("SELECT " + columns + ", minutes, unknown_minutes, 60 FROM metric_1h"))
            return (minutes, coarse)
        }
    }

    /// Changes the wall clock by `jump` for `duration`, then sets it right, then runs a week. Checks that nothing
    /// recorded before the change was deleted beyond what ordinary retention would delete by then, that the time
    /// during the change was recorded at its true time, that the jobs ran again, and that the size fits the budget.
    static func check(jump: TimeInterval, for duration: TimeInterval, corrected: Bool) async throws {
        let (fixture, provider) = try await Self.settled()
        let before = try await Self.rows(fixture)
        let changedAt = fixture.clock.wall
        fixture.clock.setWall(changedAt.addingTimeInterval(jump))
        try await fixture.simulate(provider, for: duration)
        if corrected {
            fixture.clock.setWall(changedAt.addingTimeInterval(duration))
        }
        try await fixture.simulate(provider, for: 1800)
        let truth = changedAt.addingTimeInterval(duration + 1800)

        let after = try await Self.rows(fixture)
        #expect(before.coarse.isSubset(of: after.coarse), "no fifteen-minute or hourly row was deleted or changed")
        let lostMinutes = before.minutes.subtracting(after.minutes)
        let oldestKept = Int64(truth.timeIntervalSince1970 - 2 * Self.day)
        #expect(lostMinutes.allSatisfy { $0.start < oldestKept }, "only minutes past their retention went")
        #expect(try await fixture.count("metric_15m") > 0)
        let future = try await fixture.store.database.pool.read { connection in
            try Int.fetchOne(
                connection,
                sql: "SELECT (SELECT count(*) FROM metric_1m_recent WHERE start > ?1) "
                    + "+ (SELECT count(*) FROM metric_1m WHERE start > ?1)",
                arguments: [truth.timeIntervalSince1970]
            )
        }
        #expect(future == 0, "nothing was stamped with the wrong time")

        try await fixture.simulate(provider, for: 7 * Self.day, pullEvery: 1800)
        let now = fixture.clock.wall.addingTimeInterval(corrected ? 0 : -jump)
        let reached = try await fixture.store.database.pool.read { connection in
            let row = try Row.fetchOne(connection, sql: "SELECT downsampled_through, retained_on FROM metric_progress")
            let downsampled: Int64? = row?[0]
            let retained: Int64? = row?[1]
            return (downsampled, retained)
        }
        let (downsampled, retained) = reached
        let today = Int64(now.timeIntervalSince1970) / 86400 * 86400
        #expect(downsampled == today - 86400 || downsampled == today, "downsampling caught up")
        #expect(retained == today, "retention ran today")
        let range = DateInterval(start: changedAt.addingTimeInterval(jump), duration: duration)
        let quarters = try await fixture.store.history(of: provider.metrics, in: range, resolution: .quarterHour)
        let during = corrected
            ? try await fixture.store.history(
                of: provider.metrics,
                in: DateInterval(start: changedAt, duration: duration),
                resolution: .quarterHour
            )
            : quarters
        #expect(during.values.allSatisfy { $0.buckets.allSatisfy { $0.summary != nil } }, "the change was recorded")
        let size = try StoreMeasurementTests.size(fixture.databaseURL)
        #expect(Double(size) <= StoreMeasurementTests.budget(series: 2))
    }

    @Test func `a clock a year ahead for 25 hours, then set right, erases nothing`() async throws {
        try await Self.check(jump: Self.year, for: 25 * 3600, corrected: true)
    }

    @Test func `a clock a year behind for 25 hours, then set right, erases nothing`() async throws {
        try await Self.check(jump: -Self.year, for: 25 * 3600, corrected: true)
    }

    @Test func `a clock set back three hours erases nothing`() async throws {
        try await Self.check(jump: -3 * 3600, for: 3600, corrected: false)
    }

    /// After a restart the wall clock is all there is, but store time never goes back: a restart with the clock
    /// behind carries on from the last store time, and nothing recorded is overwritten.
    @Test func `a restart with the wall clock behind carries on from the last store time`() async throws {
        let (fixture, provider) = try await Self.settled()
        let before = try await Self.rows(fixture)
        await fixture.store.close()
        fixture.clock.restartMonotonic()
        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(-2 * 3600))
        let store = try await fixture.reopened()
        let sampler = GeneratedProvider(clock: fixture.clock, metrics: provider.metrics, interval: 30)
        for _ in 0 ..< 6 {
            fixture.clock.advance(by: 600)
            try await store.pull(from: sampler)
        }
        let after = try await Self.rows(store)
        #expect(before.coarse.isSubset(of: after.coarse))
        #expect(before.minutes.isSubset(of: after.minutes), "no minute was overwritten")
        #expect(after.minutes.count > before.minutes.count, "it carried on recording")
    }

    /// A Mac that starts with its clock a year ahead, set right five minutes later: the correction is followed, and
    /// nothing recorded before is deleted.
    @Test func `a correction soon after a restart is followed`() async throws {
        let (fixture, provider) = try await Self.settled()
        let before = try await Self.rows(fixture)
        await fixture.store.close()
        let restartAt = fixture.clock.wall.addingTimeInterval(3600)
        fixture.clock.restartMonotonic()
        fixture.clock.setWall(restartAt.addingTimeInterval(Self.year))
        let store = try await fixture.reopened()
        let sampler = GeneratedProvider(clock: fixture.clock, metrics: provider.metrics, interval: 30)
        try await store.pull(from: sampler)
        fixture.clock.advance(by: 300)
        fixture.clock.setWall(restartAt.addingTimeInterval(300))
        try await store.pull(from: sampler)
        for _ in 0 ..< 6 {
            fixture.clock.advance(by: 600)
            try await store.pull(from: sampler)
        }
        let after = try await Self.rows(store)
        #expect(before.coarse.isSubset(of: after.coarse))
        #expect(before.minutes.isSubset(of: after.minutes))
        let ahead = try await store.database.pool.read { connection in
            try Int.fetchOne(connection, sql: "SELECT count(*) FROM metric_1m_recent WHERE start > ?", arguments: [
                fixture.clock.wall.timeIntervalSince1970,
            ])
        }
        #expect(ahead == 0, "nothing was written while the clock was wrong")
        let recorded = try await store.recordedThrough()
        #expect(recorded.map { abs($0.timeIntervalSince(fixture.clock.wall)) < 120 } == true)
    }

    /// Restarts the Mac at a wall-clock time and runs a new sampler for a while, pulling every ten minutes.
    static func restart(
        _ fixture: StoreFixture,
        at wall: Date,
        for duration: TimeInterval,
        metrics: [MetricID]
    ) async throws -> MetricsStore {
        fixture.clock.restartMonotonic()
        fixture.clock.setWall(wall)
        let store = try await fixture.reopened()
        let sampler = GeneratedProvider(clock: fixture.clock, metrics: metrics, interval: 30)
        let end = fixture.clock.now().monotonic + duration
        while fixture.clock.now().monotonic < end {
            fixture.clock.advance(by: 600)
            try await store.pull(from: sampler)
        }
        return store
    }

    static func jobsRan(_ store: MetricsStore, today: Date) async throws -> Bool {
        let reached = try await store.database.pool.read { connection in
            let row = try Row.fetchOne(connection, sql: "SELECT downsampled_through, retained_on FROM metric_progress")
            let downsampled: Int64? = row?[0]
            let retained: Int64? = row?[1]
            return (downsampled, retained)
        }
        let day = Int64(today.timeIntervalSince1970) / 86400 * 86400
        return reached.0.map { $0 >= day - 86400 } == true && reached.1 == day
    }

    /// A Mac starts with its clock a month behind, where the store holds history, runs three hours, and starts again
    /// with the right clock. Store time never lands on that history: nothing is overwritten, nothing stalls, and the
    /// time is right afterwards.
    @Test func `a restart a month behind, inside the history, then with the right clock`() async throws {
        let (fixture, provider) = try await Self.settled()
        try await StoreMeasurementTests.writePastYear(fixture, before: StoreFixture.midnight)
        let before = try await Self.rows(fixture)
        let lastTime = fixture.clock.wall
        await fixture.store.close()

        let wrong = try await Self.restart(
            fixture,
            at: lastTime.addingTimeInterval(-30 * Self.day),
            for: 3 * 3600,
            metrics: provider.metrics
        )
        let during = try await Self.rows(wrong)
        #expect(before.minutes.isSubset(of: during.minutes) && before.coarse.isSubset(of: during.coarse))
        let added = during.minutes.subtracting(before.minutes)
        #expect(!added.isEmpty, "it carried on recording")
        #expect(added.allSatisfy { $0.start >= Int64(lastTime.timeIntervalSince1970) - 60 }, "on from where it was")
        await wrong.close()

        let right = lastTime.addingTimeInterval(3 * 3600 + 600)
        let store = try await Self.restart(fixture, at: right, for: Self.day, metrics: provider.metrics)
        let after = try await Self.rows(store)
        let due = Self.stillDue(before.coarse, at: fixture.clock.wall)
        #expect(due.isSubset(of: after.coarse), "no coarse row was deleted or recomputed")
        #expect(try await Self.jobsRan(store, today: fixture.clock.wall))
        let recorded = try await store.recordedThrough()
        #expect(recorded.map { abs($0.timeIntervalSince(fixture.clock.wall)) < 700 } == true, "the time is right")
    }

    /// A Mac starts with its clock a year ahead and runs 25 hours past the quarter hour, then starts again with the
    /// right clock. The only cost is the stated one: that boot's readings are stamped ahead, and retention moved its
    /// reference at most two days a run. Earlier history reads at its right times, and the jobs run.
    @Test func `a restart a year ahead for 25 hours, then with the right clock`() async throws {
        let (fixture, provider) = try await Self.settled()
        let before = try await Self.rows(fixture)
        let lastTime = fixture.clock.wall
        await fixture.store.close()

        let ahead = try await Self.restart(
            fixture,
            at: lastTime.addingTimeInterval(Self.year),
            for: 25 * 3600,
            metrics: provider.metrics
        )
        await ahead.close()
        let right = lastTime.addingTimeInterval(25 * 3600 + 600)
        let store = try await Self.restart(fixture, at: right, for: Self.day, metrics: provider.metrics)

        let after = try await Self.rows(store)
        let due = Self.stillDue(before.coarse, at: fixture.clock.wall)
        #expect(due.isSubset(of: after.coarse), "no coarse row was deleted or recomputed")
        let firstDay = DateInterval(start: StoreFixture.at(Self.day), duration: Self.day)
        let earlier = try await store.history(of: provider.metrics, in: firstDay, resolution: .quarterHour)
        #expect(earlier.values.allSatisfy { $0.buckets.allSatisfy { $0.summary != nil } }, "at its right times")
        #expect(try await Self.jobsRan(store, today: fixture.clock.wall))
        let recorded = try await store.recordedThrough()
        #expect(recorded.map { abs($0.timeIntervalSince(fixture.clock.wall)) < 700 } == true, "the time is right")
        #expect(try Double(StoreMeasurementTests.size(fixture.databaseURL)) <= StoreMeasurementTests.budget(series: 2))
    }

    /// The app quits and starts again in the same boot, with the wall clock now a year ahead: store time carries on
    /// by the monotonic clock and takes nothing from the wall clock.
    @Test func `an app relaunch within one boot takes nothing from the wall clock`() async throws {
        let (fixture, provider) = try await Self.settled()
        let trueTime = fixture.clock.wall
        await fixture.store.close()
        fixture.clock.setWall(trueTime.addingTimeInterval(Self.year))
        let store = try await fixture.reopened()
        let sampler = GeneratedProvider(clock: fixture.clock, metrics: provider.metrics, interval: 30)
        for _ in 0 ..< 6 {
            fixture.clock.advance(by: 600)
            try await store.pull(from: sampler)
        }
        let newest = try await store.database.pool.read { connection in
            try Int64.fetchOne(connection, sql: "SELECT max(start) FROM metric_1m_recent")
        }
        let now = trueTime.addingTimeInterval(3600).timeIntervalSince1970
        #expect(newest.map { abs(Double($0) - now) < 180 } == true, "stamped by store time")
        let recorded = try await store.recordedThrough()
        #expect(recorded.map { abs($0.timeIntervalSince(fixture.clock.wall)) < 120 } == true, "read in wall time")
    }
}
