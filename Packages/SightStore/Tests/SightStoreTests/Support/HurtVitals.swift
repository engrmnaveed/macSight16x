// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import SightVitals

/// A database with a little vitals history of two metrics, changed by plain SQL and closed: as another program of the
/// person's could leave it, or a failing disk. SQLite's own check finds nothing wrong with any that the tests make.
struct HurtVitals {
    /// What a hurt row holds where it holds text. No message may repeat it.
    static let text = "text-of-a-row"

    /// The metric whose rows a test hurts, and one of another source that stays sound.
    static let hurt = TestSource.cpu
    static let sound = TestSource.disk

    /// The day whose minutes are not downsampled yet, in Unix seconds.
    static let day = Int64(StoreFixture.midnight.timeIntervalSince1970)

    /// From the day before, of which the coarse rows are, to the last minute.
    static let range = DateInterval(start: StoreFixture.at(-86400), end: StoreFixture.at(6 * 3600 + 300))

    let folder: TemporaryFolder

    var url: URL {
        folder.file("Sight.sqlite")
    }

    static func make(_ change: String) async throws -> HurtVitals {
        let file = try HurtVitals(folder: TemporaryFolder())
        let database = try await SightDatabase.open(at: file.url)
        try await database.pool.write { try insertHistory(in: $0) }
        database.close()
        // As another program opens it: SQLite looks at no reference unless it is told to.
        var configuration = Configuration()
        configuration.foreignKeysEnabled = false
        let other = try DatabaseQueue(path: file.url.path(percentEncoded: false), configuration: configuration)
        try await other.write { try $0.execute(sql: change) }
        try other.close()
        return file
    }

    /// Twenty sealed minutes and five recent ones of today, a quarter and an hour of the day before, and a gap.
    private static func insertHistory(in connection: Database) throws {
        for (series, source) in [(1, hurt), (2, sound)] {
            try connection.execute(
                sql: "INSERT INTO metric_series (id, source, name, instance_kind) VALUES (?, ?, ?, 0)",
                arguments: [series, source.id.text, source.metric.name.text]
            )
            for minute in 0 ..< 20 {
                try connection.execute(
                    sql: "INSERT INTO metric_1m VALUES (?, ?, 1, 1, 1, 1, 3, 1)",
                    arguments: [series, day + Int64(minute * 60)]
                )
            }
            for minute in 0 ..< 5 {
                try connection.execute(
                    sql: "INSERT INTO metric_1m_recent VALUES (?, ?, 1, 1, 1, 1, 3, 1)",
                    arguments: [day + Int64(6 * 3600 + minute * 60), series]
                )
            }
            for table in ["metric_15m", "metric_1h"] {
                try connection.execute(
                    sql: "INSERT INTO \(table) VALUES (?, ?, 1, 1, 1, 1, 15, 0, 0)", arguments: [series, day - 86400]
                )
            }
            try connection.execute(
                sql: "INSERT INTO metric_gap VALUES (?, ?, ?, 'sourceFailed')",
                arguments: [source.id.text, day + 1200, day + 1260]
            )
        }
        try connection.execute(
            sql: """
            UPDATE metric_progress SET pulled_through = :end, moved_through = :sealed, downsampled_through = :day,
              retained_on = :day, retention_reference = :day, clock_last_store_time = :end
            """,
            arguments: ["end": day + 6 * 3600 + 300, "sealed": day + 6 * 3600, "day": day]
        )
    }

    /// Opens the store over it, ten seconds after its last minute if no clock is given.
    func open(_ clock: ManualStoreClock = Self.clock()) async throws -> MetricsStore {
        try await MetricsStore.open(at: url, clock: clock)
    }

    static func clock() -> ManualStoreClock {
        ManualStoreClock(wall: range.end.addingTimeInterval(10))
    }

    /// Pulls past the first quarter of an hour and then once a day for three days, so that every job runs, and leaves
    /// the clock there. A job that stops fails its pull.
    static func pullThreeDays(_ store: MetricsStore, _ clock: ManualStoreClock) async throws {
        let provider = ScriptedProvider(clock: clock)
        for wait in [0, 16 * 60, 86400, 86400, 86400] {
            clock.advance(by: TimeInterval(wait))
            try await store.pull(from: provider)
        }
    }

    /// How many rows are left that the jobs should have moved or deleted by a time: minutes past their 48 hours, and
    /// gaps with an end that is no time.
    static func overdue(in store: MetricsStore, at time: Date) async throws -> Int {
        let cut = Int64(time.timeIntervalSince1970) - 48 * 3600
        return try await store.database.pool.read { connection in
            try Int.fetchOne(
                connection,
                sql: """
                SELECT (SELECT count(*) FROM metric_1m WHERE start < :cut)
                  + (SELECT count(*) FROM metric_1m_recent WHERE start < :cut)
                  + (SELECT count(*) FROM metric_gap WHERE typeof(finish) <> 'real' OR abs(finish) > 1e12)
                """,
                arguments: ["cut": cut]
            ) ?? -1
        }
    }

    /// How many of a metric's minutes a table of coarse rows counts in the day that a test downsampled.
    static func minutesCounted(in store: MetricsStore, of series: Int) async throws -> Int {
        try await store.database.pool.read { connection in
            try Int.fetchOne(
                connection,
                sql: "SELECT ifnull(sum(minutes), 0) FROM metric_15m WHERE series = ? AND start >= ?",
                arguments: [series, day]
            ) ?? 0
        }
    }
}
