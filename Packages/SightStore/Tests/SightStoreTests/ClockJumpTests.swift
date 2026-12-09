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
        let values: String
    }

    /// The rows of every tier. A minute reads the same whichever minute table holds it.
    static func rows(_ fixture: StoreFixture) async throws -> (minutes: Set<Kept>, coarse: Set<Kept>) {
        try await rows(fixture.store)
    }

    static func rows(_ store: MetricsStore) async throws -> (minutes: Set<Kept>, coarse: Set<Kept>) {
        try await store.database.pool.read { connection in
            func kept(_ sql: String) throws -> Set<Kept> {
                try Set(Row.fetchAll(connection, sql: sql).map { row in
                    Kept(series: row[0], start: row[1], values: row.description)
                })
            }
            let columns = "series, start, mean, lowest, highest, latest"
            let minutes = try kept("SELECT " + columns + ", readings, unknown FROM metric_1m")
                .union(kept("SELECT " + columns + ", readings, unknown FROM metric_1m_recent"))
            let coarse = try kept("SELECT " + columns + ", minutes, 15 FROM metric_15m")
                .union(kept("SELECT " + columns + ", minutes, 60 FROM metric_1h"))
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
}
