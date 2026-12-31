// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore

/// A Mac on which Sight is opened now and then, at noon and for some minutes, and stores the vitals and what connects.
/// Its days are counted from the one on which Sight first ran. A year of vitals is there from before that, a row a day.
struct VisitedMac {
    /// What the vitals' tables held at the end of a visit.
    struct Kept {
        /// The days of the coarse rows, in order, but for those that a wrong clock put ahead.
        let quarterHours: [Int]
        let hours: [Int]
        /// How many days old the oldest row of each tier was, by the right clock.
        let oldestMinute: Double
        let oldestQuarterHour: Double
        let oldestHour: Double
    }

    private static let day = 86400.0
    private static let noon = 43200.0

    private let fixture: StoreFixture

    init() async throws {
        fixture = try await StoreFixture()
        let first = Int64(StoreFixture.midnight.timeIntervalSince1970)
        try await fixture.store.database.pool.write { connection in
            try connection.execute(sql: JobTests.insertSeries)
            for day in Int64(-364) ..< 0 {
                for table in ["metric_15m", "metric_1h"] {
                    try connection.execute(
                        sql: "INSERT INTO " + table + " VALUES (1, ?, 1, 1, 1, 1, 1, 0, 0)",
                        arguments: [first + day * 86400]
                    )
                }
            }
        }
        await fixture.store.close()
    }

    /// Opens Sight on some days, one after another, each time with the clock so many days ahead. It pulls as it starts,
    /// and so often once the first quarter of an hour is over, a minute apart.
    @discardableResult
    func open(on days: some Sequence<Int>, ahead: Int = 0, pulls: Int = 3) async throws -> [Kept] {
        var kept: [Kept] = []
        for day in days {
            try await kept.append(open(on: day, ahead: ahead, pulls: pulls))
        }
        return kept
    }

    private func open(on day: Int, ahead: Int, pulls: Int) async throws -> Kept {
        let began = StoreFixture.at(Double(day + ahead) * Self.day + Self.noon)
        fixture.clock.restartMonotonic()
        fixture.clock.setWall(began)
        let store = try await fixture.reopened()
        let sampler = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(1), interval: 60)
        try await store.pull(from: sampler)
        let connections = FlowStore(database: store.database)
        // It stores nothing before it was told which programs are browsers.
        try await connections.scrubFarEnds(of: Made.unrelated)
        let run = try FlowRun(capabilities: .sampling, started: began, streamOffset: 0, offsetSettled: true)
        let id = try await connections.openRun(run)
        fixture.clock.advance(by: ClockGuard.followWindow)
        for _ in 0 ..< pulls {
            fixture.clock.advance(by: 60)
            try await store.pull(from: sampler)
        }
        let ended = fixture.clock.wall
        try await connections.write(FlowBatch(runs: [
            FlowRunProgress(run: id, of: run, readThrough: ended, latestLook: ended, ended: ended),
        ]))
        let kept = try await kept(in: store, at: ended.addingTimeInterval(-Double(ahead) * Self.day))
        await store.close()
        return kept
    }

    private func kept(in store: MetricsStore, at now: Date) async throws -> Kept {
        try await store.database.pool.read { connection in
            func starts(_ tables: String...) throws -> [Double] {
                try tables.flatMap {
                    try Double.fetchAll(connection, sql: "SELECT DISTINCT start FROM " + $0 + " ORDER BY start")
                }.map { $0 - StoreFixture.midnight.timeIntervalSince1970 }
            }
            let right = now.timeIntervalSince(StoreFixture.midnight)
            func days(_ starts: [Double]) -> [Int] {
                Set(starts.filter { $0 <= right }.map { Int(($0 / Self.day).rounded(.down)) }).sorted()
            }
            func oldest(_ starts: [Double]) -> Double {
                (right - (starts.min() ?? right)) / Self.day
            }
            let (quarterHours, hours) = try (starts("metric_15m"), starts("metric_1h"))
            return try Kept(
                quarterHours: days(quarterHours),
                hours: days(hours),
                oldestMinute: oldest(starts("metric_1m", "metric_1m_recent")),
                oldestQuarterHour: oldest(quarterHours),
                oldestHour: oldest(hours)
            )
        }
    }
}
