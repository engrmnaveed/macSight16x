// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

struct JobTests {
    static let day: TimeInterval = 86400
    static let insertSeries = """
    INSERT INTO metric_series (id, source, name, instance_kind) VALUES (1, 'cpu', 'cpu.user', 0)
    """

    /// The fifteen-minute summary the formula gives, worked out here without the store.
    static func expectedQuarter(
        _ provider: GeneratedProvider,
        metric index: Int,
        start: TimeInterval
    ) -> BucketSummary? {
        var means: [Double] = []
        var lowest = Double.infinity
        var highest = -Double.infinity
        var latest: Double?
        for minute in stride(from: start, to: start + 900, by: 60) {
            let known = stride(from: minute, to: minute + 60, by: provider.interval).compactMap { time -> Double? in
                if case let .known(value) = provider.value(index, time) {
                    value
                } else {
                    nil
                }
            }
            guard !known.isEmpty else { continue }
            means.append(known.reduce(0, +) / Double(known.count))
            lowest = min(lowest, known.min() ?? lowest)
            highest = max(highest, known.max() ?? highest)
            latest = known.last
        }
        guard let latest, !means.isEmpty else { return nil }
        return BucketSummary(
            average: means.reduce(0, +) / Double(means.count),
            minimum: lowest,
            maximum: highest,
            last: latest,
            coverage: Double(means.count) / 15
        )
    }

    @Test func `a finished day is downsampled into buckets that match its minutes`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(2), interval: 10)
        try await fixture.simulate(provider, for: 2 * Self.day)
        let range = DateInterval(start: StoreFixture.midnight, duration: Self.day)
        let quarters = try await fixture.store.history(of: provider.metrics, in: range, resolution: .quarterHour)
        for (index, metric) in provider.metrics.enumerated() {
            let buckets = try #require(quarters[metric]?.buckets)
            #expect(buckets.count == 96)
            for bucket in buckets.dropFirst() {
                let start = bucket.start.timeIntervalSince1970
                let expected = try #require(Self.expectedQuarter(provider, metric: index, start: start))
                let summary = try #require(bucket.summary)
                #expect(abs(summary.average - expected.average) < 1e-9)
                #expect(summary.minimum == expected.minimum && summary.maximum == expected.maximum)
                #expect(summary.last == expected.last && summary.coverage == expected.coverage)
            }
        }
        let downsampled = try await fixture.store.database.pool.read { connection in
            try Int.fetchOne(connection, sql: "SELECT count(*) FROM metric_15m")
        }
        #expect(downsampled == 2 * 96, "the first day is in the fifteen-minute tier")
        #expect(try await fixture.count("metric_1h") == 2 * 24)
    }

    /// Twelve days of minutes, of which the first seven are downsampled in one go. By age, retention would delete
    /// minutes up to day ten; it stops at day eight, the first day not downsampled.
    @Test func `retention deletes by age, never a minute whose day is not downsampled`() async throws {
        let fixture = try await StoreFixture()
        _ = try await fixture.store.recordedThrough()
        let start = Int64(StoreFixture.midnight.timeIntervalSince1970)
        let days = Int64(12)
        try await fixture.store.database.pool.write { connection in
            try connection.execute(sql: Self.insertSeries)
            for minute in stride(from: start, to: start + days * 86400, by: 60) {
                try connection.execute(
                    sql: "INSERT INTO metric_1m VALUES (1, ?, 1, 1, 1, 1, 1, 0)",
                    arguments: [minute]
                )
            }
            try connection.execute(
                sql: "UPDATE metric_progress SET downsampled_through = ?, retention_reference = ?, pulled_through = ?",
                arguments: [start + 86400, start + days * 86400, start + days * 86400]
            )
        }
        let store = try await fixture.reopened()
        _ = try await store.loadedProgress()
        try await store.downsampleIfDue(at: start + days * 86400)
        try await store.retainIfDue(at: start + days * 86400)
        let reached = try await store.database.pool.read { connection in
            try Int64.fetchOne(connection, sql: "SELECT downsampled_through FROM metric_progress")
        }
        #expect(reached == start + 8 * 86400, "seven days downsampled in one go")
        let oldest = try await store.database.pool.read { connection in
            try Int64.fetchOne(connection, sql: "SELECT min(start) FROM metric_1m")
        }
        #expect(oldest == start + 8 * 86400, "minutes from the first day not downsampled on are kept")
        #expect(try await fixture.count("metric_15m") == 7 * 96)
    }

    @Test func `coarse tiers and gaps are deleted when they pass their retention`() async throws {
        let fixture = try await StoreFixture()
        let start = Int64(StoreFixture.midnight.timeIntervalSince1970)
        let year = Int64(365 * 86400)
        try await fixture.store.database.pool.write { connection in
            try connection.execute(sql: Self.insertSeries)
            try connection
                .execute(
                    sql: "INSERT INTO metric_series (id, source, name, instance_kind) VALUES (2, 'cpu', 'cpu.old', 0)"
                )
            for (series, offset) in [(1, -40 * 86400), (1, -10 * 86400), (2, -400 * 86400)] {
                try connection.execute(
                    sql: "INSERT INTO metric_15m VALUES (?, ?, 1, 1, 1, 1, 1, 0, 0)",
                    arguments: [series, start + Int64(offset)]
                )
                try connection.execute(
                    sql: "INSERT INTO metric_1h VALUES (?, ?, 1, 1, 1, 1, 1, 0, 0)",
                    arguments: [series, start + Int64(offset)]
                )
            }
            try connection.execute(
                sql: "INSERT INTO metric_gap VALUES ('cpu', ?, ?, 'notRunning')",
                arguments: [start - year - 99, start - year - 9]
            )
            for finish in [start - year - 1, start - year] {
                try connection.execute(
                    sql: "INSERT INTO metric_gap VALUES ('cpu', ?, ?, 'future')",
                    arguments: [finish - 1, finish]
                )
            }
            try connection.execute(
                sql: "UPDATE metric_progress SET retention_reference = ?, downsampled_through = ?",
                arguments: [start, start]
            )
        }
        let store = try await fixture.reopened()
        _ = try await store.loadedProgress()
        try await store.retainIfDue(at: start)
        #expect(try await fixture.dump("metric_15m").count == 1)
        #expect(try await fixture.dump("metric_1h").count == 2)
        let remaining = try await store.database.pool.read { connection in
            try Int64.fetchAll(connection, sql: "SELECT finish FROM metric_gap WHERE reason = 'future'")
        }
        #expect(remaining == [start - year])
        #expect(try await fixture.count("metric_gap") == 1)
        #expect(try await fixture.dump("metric_series").count == 1, "a series with no rows left is deleted")
    }

    @Test func `sealing moves the minutes before each six hours into the series-ordered table`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(3), interval: 30)
        try await fixture.simulate(provider, for: 7 * 3600)
        #expect(try await fixture.count("metric_1m") == 3 * 360)
        #expect(try await fixture.count("metric_1m_recent") == 3 * 60)
        let range = DateInterval(start: StoreFixture.midnight, duration: 7 * 3600 - 60)
        let minutes = try await fixture.store.history(of: provider.metrics, in: range, resolution: .minute)
        #expect(minutes.values.allSatisfy { $0.buckets.count == 419 && $0.buckets.allSatisfy { $0.summary != nil } })
    }

    /// However far store time is ahead, one retention run moves its reference at most two days.
    @Test func `one retention run moves its cut at most two days`() async throws {
        let fixture = try await StoreFixture()
        let start = Int64(StoreFixture.midnight.timeIntervalSince1970)
        try await fixture.store.database.pool.write { connection in
            try connection.execute(sql: Self.insertSeries)
            for day in Int64(0) ..< 400 {
                try connection.execute(
                    sql: "INSERT INTO metric_1h VALUES (1, ?, 1, 1, 1, 1, 1, 0, 0)",
                    arguments: [start + day * 86400]
                )
            }
            try connection.execute(
                sql: "UPDATE metric_progress SET retention_reference = ?, downsampled_through = ?",
                arguments: [start + 365 * 86400, start + 400 * 86400]
            )
        }
        let store = try await fixture.reopened()
        _ = try await store.loadedProgress()
        try await store.retainIfDue(at: start + 1000 * 86400)
        let oldest = try await store.database.pool.read { connection in
            try Int64.fetchOne(connection, sql: "SELECT min(start) FROM metric_1h")
        }
        #expect(oldest == start + 2 * 86400, "the cut moved from day 0 to day 2, not to day 635")
        let reference = try await store.database.pool.read { connection in
            try Double.fetchOne(connection, sql: "SELECT retention_reference FROM metric_progress")
        }
        #expect(reference == Double(start + 367 * 86400))
    }

    /// A day is downsampled again over newer readings: the buckets computed from the minutes now stored replace the
    /// ones that were there, and a bucket whose minutes are gone keeps its row.
    @Test func `buckets computed from newer readings replace the old ones`() async throws {
        let fixture = try await StoreFixture()
        let day = Int64(StoreFixture.midnight.timeIntervalSince1970)
        try await fixture.store.database.pool.write { connection in
            try connection.execute(sql: Self.insertSeries)
            try connection.execute(sql: "INSERT INTO metric_15m VALUES (1, ?, 5, 5, 5, 5, 15, 0, 0)", arguments: [day])
            try connection.execute(sql: "INSERT INTO metric_1h VALUES (1, ?, 5, 5, 5, 5, 60, 0, 0)", arguments: [day])
            try connection.execute(
                sql: "INSERT INTO metric_15m VALUES (1, ?, 5, 5, 5, 5, 15, 0, 0)",
                arguments: [day + 7200]
            )
            for minute in stride(from: day, to: day + 3600, by: 60) {
                try connection.execute(
                    sql: "INSERT INTO metric_1m VALUES (1, ?, 9, 9, 9, 9, 1, 0)",
                    arguments: [minute]
                )
            }
            try connection.execute(sql: "UPDATE metric_progress SET downsampled_through = ?", arguments: [day])
        }
        let store = try await fixture.reopened()
        _ = try await store.loadedProgress()
        try await store.downsampleIfDue(at: day + 25 * 3600)
        let kept = try await store.database.pool.read { connection in
            try (
                Double.fetchOne(connection, sql: "SELECT mean FROM metric_15m WHERE start = ?", arguments: [day]),
                Double.fetchOne(connection, sql: "SELECT mean FROM metric_1h WHERE start = ?", arguments: [day]),
                Double.fetchOne(connection, sql: "SELECT mean FROM metric_15m WHERE start = ?", arguments: [day + 7200])
            )
        }
        #expect(kept.0 == 9 && kept.1 == 9, "the newer readings replaced the buckets")
        #expect(kept.2 == 5, "a bucket whose minutes are gone keeps its row")
    }
}
