// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// Size on disk and read times.
///
/// Every run checks a year's history at a tenth of the budget's scale: 25 series, and the budget scaled to them. The
/// WAL's cap does not grow with the number of series, so it is counted whole and only the rest is scaled. Every run
/// also records the read times, held only to a loose second; the ticket's 50 ms is asserted in the full run. The full
/// year, 250 series through the real pipeline, takes about ten minutes and runs only when asked for:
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

    @Test func `a year of 25 series stays within a tenth of the budget, and the four ranges read fast`() async throws {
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

        let times = try await Self.readTimes(fixture, metric: provider.metrics[0], warmRuns: 5)
        // The times are recorded, not held to the ticket's 50 ms: a shared CI runner can be many times slower than a
        // laptop and runs other tests beside this one. The full run asserts 50 ms (`SIGHT_MEASURE=store`). The
        // one-second guard here only catches a read gone wrong by orders of magnitude, such as a lost index.
        for (range, time) in times {
            Self.report("\(range): cold \(time.cold), warm median \(time.warmMedian), warm max \(time.warmMaximum)")
            #expect(time.cold < .seconds(1), "\(range): cold \(time.cold)")
            #expect(time.warmMaximum < .seconds(1), "\(range): warm at most \(time.warmMaximum)")
        }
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
    }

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
        let now = fixture.clock.wall
        let ranges = [
            ChartRange(name: "1 h", length: 3600, resolution: .minute),
            ChartRange(name: "24 h", length: day, resolution: .minute),
            ChartRange(name: "7 d", length: 7 * day, resolution: .quarterHour),
            ChartRange(name: "30 d", length: 30 * day, resolution: .quarterHour),
        ]
        var results: [(String, ReadTime)] = []
        for chart in ranges {
            let (name, length, resolution) = (chart.name, chart.length, chart.resolution)
            let range = DateInterval(start: now.addingTimeInterval(-length), end: now)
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
