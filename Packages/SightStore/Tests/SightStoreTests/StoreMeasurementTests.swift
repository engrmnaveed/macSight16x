// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Synchronization
import Testing

/// Size on disk, what a read touches, and read times.
///
/// Every run checks a year's history at a tenth of the budget's scale: 25 series, and the budget scaled to them. The
/// WAL's cap does not grow with the number of series, so it is counted whole and only the rest is scaled. Every run
/// also checks the statements the store's own read runs, for the four ranges a chart draws and for a year in hours: how
/// many there are, and that each searches its table by a key, by SQLite's own plan of it. It times nothing. The times,
/// and the ticket's 50 ms, belong to the full run. The full year, 250 series through the real pipeline, takes about ten
/// minutes and runs only when asked for:
///
///     SIGHT_MEASURE=store swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter StoreMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §10.
@Suite(.serialized)
struct StoreMeasurementTests {
    /// The approved budget for the database and its WAL: 300 MB for 250 series awake all day for a year.
    static let budgetBytes = 300_000_000.0
    static let budgetSeries = 250.0
    /// The WAL is cut back to this after each checkpoint (`journal_size_limit`), whatever the number of series.
    static let walCap = 8_388_608.0
    static let day: TimeInterval = 86400

    static var fullRunRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "store"
    }

    static func report(_ text: String) {
        print("MEASURE " + text)
    }

    @Test func `a year of 25 series stays within a tenth of the budget, and every range is read by its keys`(
    ) async throws {
        let series = 25
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(series), interval: 60)
        try await fixture.simulate(provider, for: 1800, pullEvery: 1800)
        try await Self.writePastYear(fixture, before: fixture.clock.wall)
        try await fixture.simulate(provider, for: 4 * Self.day, pullEvery: 1800)

        let size = try Self.size(fixture.databaseURL)
        let budget = Self.budget(series: series)
        Self.report("CI scale: \(series) series, \(size) bytes, budget \(Int(budget))")
        try await Self.reportSize(fixture, series: series)
        #expect(Double(size) <= budget, "\(size) bytes for \(series) series")

        // What makes a read slow by orders of magnitude, a lost index or a statement more for every bucket, shows in
        // the statements and their plans, on a busy machine as on a quiet one. The full run times the reads.
        for range in Self.chartRanges + [Self.yearInHours] {
            let plans = try await Self.plans(ofReading: provider.metrics[0], over: range, in: fixture)
            #expect(plans == Self.expectedPlans(of: range.resolution), "\(range.name)")
        }
    }

    /// The check above must tell a statement that lost its index: SQLite then plans a walk of the whole table, not a
    /// search of one series. Shown with the unary `+` that keeps SQLite from using the column's index.
    @Test func `a statement that cannot use its index is planned as a scan`() async throws {
        let fixture = try await StoreFixture()
        let lost = StoreSQL.quarters.replacing("series = ?", with: "+series = 1").replacing("?", with: "0")
        let plans = try await fixture.store.database.pool.read { try Self.plan(of: lost, in: $0) }
        #expect(plans.first == "SCAN metric_15m")
        #expect(!plans.contains { Self.expectedPlans(of: .quarterHour).contains($0) })
    }

    @Test(.enabled(if: Self.fullRunRequested), .timeLimit(.minutes(60)))
    func `a full year of 250 series through the real pipeline`() async throws {
        let series = 250
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(series), interval: 60)
        let started = ContinuousClock.now
        var peakWAL = 0
        let walPath = fixture.databaseURL.path(percentEncoded: false) + "-wal"
        for _ in 0 ..< 365 * 48 {
            try await fixture.simulate(provider, for: 1800, pullEvery: 1800)
            let wal = (try? FileManager.default.attributesOfItem(atPath: walPath)[.size] as? Int) ?? 0
            peakWAL = max(peakWAL, wal)
        }
        Self.report("year simulated in \(ContinuousClock.now - started); largest WAL \(peakWAL) bytes")
        try await Self.reportSize(fixture, series: series)

        try await Self.measureDay(fixture, provider: provider)
        try await Self.reportSize(fixture, series: series)

        for (range, time) in try await Self.readTimes(fixture, metric: provider.metrics[0], warmRuns: 20) {
            Self.report("\(range): cold \(time.cold), warm median \(time.warmMedian), warm max \(time.warmMaximum)")
            #expect(time.cold < .milliseconds(50), "\(range): cold \(time.cold)")
            #expect(time.warmMaximum < .milliseconds(50), "\(range): warm at most \(time.warmMaximum)")
        }
    }

    /// One day at the real cadence: a pull a minute, every metric read every five seconds. Bytes written are split
    /// between pulls that only wrote their minute and pulls that also ran a job.
    static func measureDay(_ fixture: StoreFixture, provider: GeneratedProvider) async throws {
        let measured = GeneratedProvider(clock: fixture.clock, metrics: provider.metrics, interval: 5)
        let secureDelete = try await fixture.store.database.pool.write { connection in
            try Int.fetchOne(connection, sql: "PRAGMA secure_delete")
        }
        report("secure_delete \(secureDelete ?? -1)")
        let start = try Usage.now()
        let started = ContinuousClock.now
        var plain: (bytes: UInt64, count: Int) = (0, 0)
        var jobs: [String: UInt64] = [:]
        for _ in 0 ..< 1440 {
            let before = try Usage.now()
            let reached = await fixture.store.progress
            fixture.clock.advance(by: 60)
            try await fixture.store.pull(from: measured)
            let bytes = try Usage.now().bytesWritten - before.bytesWritten
            let now = await fixture.store.progress
            var ran: [String] = []
            if now?.movedThrough != reached?.movedThrough {
                ran.append("seal")
            }
            if now?.downsampledThrough != reached?.downsampledThrough {
                ran.append("downsample")
            }
            if now?.retainedOn != reached?.retainedOn {
                ran.append("retention")
            }
            if ran.isEmpty {
                plain = (plain.bytes + bytes, plain.count + 1)
            } else {
                jobs[ran.joined(separator: "+"), default: 0] += bytes
            }
        }
        let end = try Usage.now()
        report("one day at one pull a minute, 250 series read every 5 s: \(ContinuousClock.now - started) wall")
        report(String(format: "CPU per day: %.2f s", end.cpuSeconds - start.cpuSeconds))
        report("bytes written per day: \(end.bytesWritten - start.bytesWritten)")
        report("of which \(plain.count) plain pulls: \(plain.bytes); pulls with jobs: \(jobs)")
    }

    // MARK: - Helpers

    /// Writes a year of downsampled history before a date, day by day in the order downsampling writes it:
    /// hourly rows for a year, fifteen-minute rows for the last 31 days.
    static func writePastYear(_ fixture: StoreFixture, before date: Date) async throws {
        let end = Int64(date.timeIntervalSince1970) / 86400 * 86400
        try await fixture.store.database.pool.write { connection in
            let ids = try Int64.fetchAll(connection, sql: "SELECT id FROM metric_series")
            let quarter = try connection
                .makeStatement(sql: "INSERT INTO metric_15m VALUES (?, ?, ?, ?, ?, ?, 15, 0, 0)")
            let hour = try connection.makeStatement(sql: "INSERT INTO metric_1h VALUES (?, ?, ?, ?, ?, ?, 60, 0, 0)")
            for dayStart in stride(from: end - 365 * 86400, to: end, by: 86400) {
                for id in ids {
                    for start in stride(from: dayStart, to: dayStart + 86400, by: 900) {
                        let values = values(series: id, start: start)
                        if dayStart >= end - 31 * 86400 {
                            try quarter.execute(arguments: [id, start] + values)
                        }
                        if start % 3600 == 0 {
                            try hour.execute(arguments: [id, start] + values)
                        }
                    }
                }
            }
        }
    }

    /// Mean, lowest, highest and last of a made-up bucket: fractional shares, whole byte counts.
    static func values(series: Int64, start: Int64) -> StatementArguments {
        let phase = Double((start / 900 + series * 13) % 400)
        if series % 3 == 2 {
            let bytes = 1_000_000_000 + Double(start - 1_700_000_000) * 3
            return [bytes, bytes - 2000, bytes + 2000, bytes + 1500]
        }
        return [phase / 401.3, phase / 433.1, phase / 397.7, phase / 409.9]
    }

    static func size(_ url: URL) throws -> Int {
        let path = url.path(percentEncoded: false)
        return try [path, path + "-wal"].reduce(0) { total, file in
            guard FileManager.default.fileExists(atPath: file) else { return total }
            return try total + ((FileManager.default.attributesOfItem(atPath: file)[.size] as? Int) ?? 0)
        }
    }

    static func reportSize(_ fixture: StoreFixture, series: Int) async throws {
        let size = try Self.size(fixture.databaseURL)
        let counts = try await fixture.store.database.pool.read { connection in
            try ["metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap"].map {
                try "\($0) \(Int.fetchOne(connection, sql: "SELECT count(*) FROM " + $0) ?? 0)"
            } + [
                "pages \(Int.fetchOne(connection, sql: "PRAGMA page_count") ?? 0)",
                "free pages \(Int.fetchOne(connection, sql: "PRAGMA freelist_count") ?? 0)",
            ]
        }
        let wal = (try? FileManager.default
            .attributesOfItem(atPath: fixture.databaseURL.path(percentEncoded: false) + "-wal")[.size] as? Int) ?? 0
        report("size \(size) bytes (WAL \(wal), \(size / series) per series); " + counts.joined(separator: ", "))
        #expect(Double(size) <= budget(series: series))
    }

    /// The budget for a number of series: the WAL's cap, and the rest of 300 MB scaled from 250 series.
    static func budget(series: Int) -> Double {
        walCap + (budgetBytes - walCap) * Double(series) / budgetSeries
    }

    struct ChartRange {
        let name: String
        let length: TimeInterval
        let resolution: HistoryResolution

        /// The range, ending at a date.
        func range(endingAt end: Date) -> DateInterval {
            DateInterval(start: end.addingTimeInterval(-length), end: end)
        }
    }

    /// The four ranges a chart draws.
    static let chartRanges = [
        ChartRange(name: "1 h", length: 3600, resolution: .minute),
        ChartRange(name: "24 h", length: day, resolution: .minute),
        ChartRange(name: "7 d", length: 7 * day, resolution: .quarterHour),
        ChartRange(name: "30 d", length: 30 * day, resolution: .quarterHour),
    ]

    /// A year in hours, which no chart draws: read here so the hourly table is checked too.
    static let yearInHours = ChartRange(name: "1 y", length: 365 * day, resolution: .hour)

    struct ReadTime {
        let cold: Duration
        let warmMedian: Duration
        let warmMaximum: Duration
    }

    /// The four chart ranges, ending now, for one metric. Cold is the first read on a store just opened; warm is
    /// repeated reads on one store.
    static func readTimes(
        _ fixture: StoreFixture,
        metric: MetricID,
        warmRuns: Int
    ) async throws -> [(String, ReadTime)] {
        var results: [(String, ReadTime)] = []
        for chart in chartRanges {
            let (name, resolution) = (chart.name, chart.resolution)
            let range = chart.range(endingAt: fixture.clock.wall)
            let cold = try await fixture.reopened()
            let clock = ContinuousClock()
            var history: [MetricID: RecordedHistory] = [:]
            let coldTime = try await clock.measure {
                history = try await cold.history(of: [metric], in: range, resolution: resolution)
            }
            #expect(history[metric]?.buckets.contains { $0.summary != nil } == true, "\(name)")
            await cold.close()
            var warm: [Duration] = []
            for _ in 0 ..< warmRuns {
                try await warm.append(clock.measure {
                    _ = try await fixture.store.history(of: [metric], in: range, resolution: resolution)
                })
            }
            warm.sort()
            results.append((
                name,
                ReadTime(cold: coldTime, warmMedian: warm[warm.count / 2], warmMaximum: warm[warm.count - 1])
            ))
        }
        return results
    }

    enum Failure: Error {
        case usageUnreadable
    }

    /// CPU time and bytes written to disk by this process so far, from `proc_pid_rusage`.
    struct Usage {
        let cpuSeconds: Double
        let bytesWritten: UInt64

        static func now() throws -> Usage {
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            guard status == 0 else { throw Failure.usageUnreadable }
            // The CPU times are in Mach time units, which are not nanoseconds on Apple silicon.
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            let units = Double(info.ri_user_time) + Double(info.ri_system_time)
            let nanoseconds = units * Double(timebase.numer) / Double(timebase.denom)
            return Usage(cpuSeconds: nanoseconds / 1e9, bytesWritten: info.ri_diskio_byteswritten)
        }
    }
}

// MARK: - What a read touches

extension StoreMeasurementTests {
    /// How SQLite plans each statement of one metric's read, in the order the read makes them: where the jobs had
    /// reached, the series, its source's gaps, then each table by its key.
    static func expectedPlans(of resolution: HistoryResolution) -> [String] {
        let start = [
            "SEARCH metric_progress USING INTEGER PRIMARY KEY (rowid=?)",
            "SEARCH metric_series USING INDEX sqlite_autoindex_metric_series_1 (name=? AND instance_kind=? "
                + "AND instance_index=? AND instance_text=? AND instance_truncated=?)",
            "SEARCH metric_gap USING PRIMARY KEY (source=? AND start<?)",
        ]
        // The minutes not yet downsampled, which a coarser range ends with too: the series' own, and the recent table's
        // by time, at most six hours of every series.
        let minutes = [
            "SEARCH metric_1m USING PRIMARY KEY (series=? AND start>? AND start<?)",
            "SEARCH metric_1m_recent USING PRIMARY KEY (start>? AND start<?)",
        ]
        return switch resolution {
        case .minute: start + minutes
        case .quarterHour: start + ["SEARCH metric_15m USING PRIMARY KEY (series=? AND start>? AND start<?)"] + minutes
        case .hour: start + ["SEARCH metric_1h USING PRIMARY KEY (series=? AND start>? AND start<?)"] + minutes
        }
    }

    /// The statements a connection ran, as its trace gave them.
    final class NotedStatements: Sendable {
        private let statements = Mutex<[String]>([])

        func note(_ statement: String) {
            statements.withLock { $0.append(statement) }
        }

        var all: [String] {
            statements.withLock { $0 }
        }
    }

    /// Reads one metric over a range through `MetricsStore.history(of:in:resolution:)`, the call a chart's read makes,
    /// and gives the plan of each statement that call ran. The statements are noted on the pool's connection for reads:
    /// with one read at a time the pool uses the same one each time, and if it did not, none would be noted and the
    /// plans would not match. A statement that begins or ends a transaction reads no table, so it has no plan.
    static func plans(
        ofReading metric: MetricID,
        over chart: ChartRange,
        in fixture: StoreFixture
    ) async throws -> [String] {
        let pool = fixture.store.database.pool
        let noted = NotedStatements()
        try await pool.read { connection in
            connection.trace { event in
                if case let .statement(statement) = event {
                    noted.note(statement.expandedSQL)
                }
            }
        }
        let range = chart.range(endingAt: fixture.clock.wall)
        let history = try await fixture.store.history(of: [metric], in: range, resolution: chart.resolution)
        let plans = try await pool.read { connection in
            connection.trace()
            return try noted.all.flatMap { try plan(of: $0, in: connection) }
        }
        #expect(history[metric]?.buckets.contains { $0.summary != nil } == true, "\(chart.name): there is history")
        return plans
    }

    /// SQLite's plan of a statement with its values in place (`EXPLAIN QUERY PLAN`): a line for each table it reads,
    /// a `SEARCH` with the columns it seeks by or a `SCAN` of the whole, and one for each sort it needs.
    static func plan(of statement: String, in connection: Database) throws -> [String] {
        try Row.fetchAll(connection, sql: "EXPLAIN QUERY PLAN " + statement).map { $0["detail"] }
    }
}
