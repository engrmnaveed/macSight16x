// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

struct RecordedGapTests {
    static let start = Int64(StoreFixture.midnight.timeIntervalSince1970)
    static let metrics = [MetricID("cpu.user"), MetricID("cpu.system")]
    static let range = DateInterval(start: StoreFixture.midnight, duration: 3600)
    static let insert = "INSERT INTO metric_gap VALUES ('cpu', ?, ?, ?)"
    static let names = [
        "future", "NotRunning", "notRunning\0other", String(repeating: "x", count: 100_000), "watchLimited",
    ]

    /// Both metrics have an hour of quiet minutes, with the gaps reported separately.
    static func populate(_ connection: Database) throws {
        for (index, metric) in metrics.enumerated() {
            try connection.execute(
                sql: "INSERT INTO metric_series (id, source, name, instance_kind) VALUES (?, 'cpu', ?, 0)",
                arguments: [index, metric.name.text]
            )
            for offset in stride(from: 0, to: 3600, by: 60) {
                try connection.execute(
                    sql: "INSERT INTO metric_1m VALUES (?, ?, NULL, NULL, NULL, NULL, 0, 0)",
                    arguments: [index, start + Int64(offset)]
                )
            }
        }
        for (index, name) in names.enumerated() {
            let from = start + Int64(index + 1) * 60
            try connection.execute(
                sql: "INSERT INTO metric_gap VALUES ('cpu', ?, ?, CAST(? AS TEXT))",
                arguments: [from, from + 60, Data(name.utf8)]
            )
        }
        // A known reason at the same start as an unknown one. Neither may replace the other.
        try connection.execute(sql: insert, arguments: [start + 60, start + 61, "sourceFailed"])
        try connection.execute(sql: insert, arguments: [start + 600, "bad finish", "bad reason"])
        try connection.execute(sql: insert, arguments: [-1e300, start + 1, "notRunning"])
    }

    static func reasons(_ connection: Database) throws -> [Data] {
        try Data.fetchAll(connection, sql: "SELECT CAST(reason AS BLOB) FROM metric_gap ORDER BY start, reason")
    }

    @Test func `unfamiliar names survive reopening as gaps and are counted once across metrics`() async throws {
        let fixture = try await StoreFixture()
        try await fixture.store.database.pool.write(Self.populate)
        await fixture.store.close()
        let store = try await fixture.reopened()
        let before = try await store.database.pool.read(Self.reasons)
        #expect(before.contains(Data(Self.names[2].utf8)))
        let readings = try await store.history(of: Self.metrics, in: Self.range, resolution: .minute)
        for metric in Self.metrics {
            let history = try #require(readings[metric])
            let unknown = history.gaps.filter { $0.reason == .unknown(.notReported) }
            #expect(unknown.count == Self.names.count)
            #expect(unknown.allSatisfy { $0.mayHaveMissed })
            #expect(unknown.map(\.from) == (1 ... 5).map { StoreFixture.at(Double($0 * 60)) })
            #expect(unknown.allSatisfy { $0.to.timeIntervalSince($0.from) == 60 })
            #expect(history.gaps.count == 6 && history.gaps.contains { $0.reason == .known(.sourceFailed) })
            #expect(history.buckets[0].content == .noReadDue)
            #expect(history.buckets[1 ... 5].allSatisfy { $0.content == .unknown(.notReported) })
            #expect(history.buckets[6].content == .noReadDue)
        }
        let counts = try await store.database.pool.read { connection in
            var gaps = HistoryReader.Gaps(from: Self.start, to: Self.start + 3600)
            _ = try gaps.read("cpu", in: connection)
            _ = try gaps.read("cpu", in: connection)
            return (gaps.unrecognized, gaps.unreadable)
        }
        #expect(counts.0 == 5 && counts.1 == 2)
        try await Self.checkCoarse(store)
        _ = try await store.loadedProgress()
        try await store.downsampleIfDue(at: Self.start + 90000)
        let quiet = try await store.database.pool.read { connection in
            try Int.fetchAll(connection, sql: "SELECT quiet_minutes FROM metric_1h")
        }
        #expect(quiet == [55, 55])
        #expect(try await store.database.pool.read(Self.reasons) == before)
        try await Self.checkCoarse(store)
        try await store.eraseAll()
        #expect(try await store.database.pool.read(Self.reasons).isEmpty)
        await store.close()
    }

    static func checkCoarse(_ store: MetricsStore) async throws {
        let quarters = try await store.history(of: metrics, in: range, resolution: .quarterHour)
        let hours = try await store.history(of: metrics, in: range, resolution: .hour)
        for metric in metrics {
            let buckets = try #require(quarters[metric]?.buckets)
            #expect(buckets.map(\.content) == [.unknown(.notReported), .noReadDue, .noReadDue, .noReadDue])
            #expect(hours[metric]?.buckets.first?.content == .unknown(.notReported))
        }
    }

    @Test func `a gap learned after downsampling breaks even a previously quiet coarse bucket`() async throws {
        let fixture = try await StoreFixture()
        let store = fixture.store
        try await store.database.pool.write { connection in
            try Self.populate(connection)
            try connection.execute(sql: "DELETE FROM metric_gap")
        }
        _ = try await store.loadedProgress()
        try await store.downsampleIfDue(at: Self.start + 90000)
        #expect(try await fixture.count("metric_1h") == 2)
        try await store.database.pool.write { connection in
            try connection.execute(sql: Self.insert, arguments: [Self.start, Self.start + 10, "future"])
        }
        try await Self.checkCoarse(store)
    }

    /// Near the Unix epoch a nanosecond can be lost converting both times to Date. Compare the stored values first.
    @Test func `a reversed interval counts only as unreadable even when the name is unknown`() async throws {
        let fixture = try await StoreFixture()
        try await fixture.store.database.pool.write { connection in
            try connection.execute(sql: """
            PRAGMA ignore_check_constraints = ON;
            INSERT INTO metric_gap VALUES ('cpu', 0.000000001, 0, 'future');
            PRAGMA ignore_check_constraints = OFF;
            """)
            var gaps = HistoryReader.Gaps(from: 0, to: 60)
            #expect(try gaps.read("cpu", in: connection).isEmpty)
            #expect(gaps.unreadable == 1 && gaps.unrecognized == 0)
        }
    }

    @Test(arguments: ["notRunning", "future"])
    func `a gap starting before midnight breaks quiet on both days`(reason: String) async throws {
        let fixture = try await StoreFixture()
        let store = fixture.store
        let metric = MetricID("cpu.user")
        try await store.database.pool.write { connection in
            try connection.execute(sql: JobTests.insertSeries)
            for offset in stride(from: -7200, to: 7200, by: 60) {
                try connection.execute(
                    sql: "INSERT INTO metric_1m VALUES (1, ?, NULL, NULL, NULL, NULL, 0, 0)",
                    arguments: [Self.start + Int64(offset)]
                )
            }
            try connection.execute(sql: Self.insert, arguments: [Self.start - 20, Self.start + 10, reason])
        }

        func checkRanges() async throws {
            for resolution in [HistoryResolution.minute, .quarterHour, .hour] {
                for offset in [-7200.0, 0] {
                    let range = DateInterval(start: StoreFixture.at(offset), duration: 7200)
                    let results = try await store.history(of: [metric], in: range, resolution: resolution)
                    let history = try #require(results[metric])
                    #expect(history.gaps.map(\.from) == [StoreFixture.at(-20)])
                    let breaks = history.buckets.filter { $0.content != .noReadDue }
                    let expected = offset < 0 ? -resolution.interval : 0
                    #expect(breaks.map(\.start) == [StoreFixture.at(expected)])
                    #expect(breaks.first?.content == .unknown(.notReported))
                }
            }
        }

        try await checkRanges()
        _ = try await store.loadedProgress()
        try await store.downsampleIfDue(at: Self.start + 90000)
        // Check what the job wrote before the read side can correct an all-quiet bucket.
        let quiet = try await store.database.pool.read { connection in
            try Int.fetchAll(connection, sql: "SELECT quiet_minutes FROM metric_1h ORDER BY start")
        }
        #expect(quiet == [60, 59, 59, 60])
        try await checkRanges()
    }

    @Test func `a refused second gap leaves the whole batch unwritten and a good retry succeeds`() async throws {
        let fixture = try await StoreFixture()
        let store = fixture.store
        let allowed: [GapReason] = [.notRunning, .switchedOff, .fellBehind, .sourceFailed]
        #expect(MetricsStore.gapReasons == allowed)
        let gap = try #require(ObservationGap(from: StoreFixture.at(60), to: StoreFixture.at(90), reason: .notRunning))
        let row = MinuteRow(start: Self.start, points: StoreFixture.points(from: 0, to: 60, every: 5))
        let minute = SeriesMinute(metric: Self.metrics[0], source: "cpu", row: row)
        let good = PullBatch(minutes: [minute], gaps: [SourceGap(source: "cpu", gap: gap)])
        let stored = try await store.loadedProgress()
        let next = StoreProgress(pulledThrough: Self.start + 120)
        // Compare every table, including the initial progress rows.
        let empty = try await store.database.pool.read(MigrationTests.contents)
        for table in ["metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap"] {
            #expect(empty[table]?.isEmpty == true)
        }
        for reason in GapReason.allCases where !allowed.contains(reason) {
            let second = try #require(ObservationGap(from: gap.to, to: StoreFixture.at(120), reason: reason))
            var batch = good
            batch.gaps.append(SourceGap(source: "cpu", gap: second))
            // The SQL path for stale progress returns nil. Refusal has to come before it.
            let stale = StoreProgress(pulledThrough: 1)
            await #expect(throws: StoreError.writeFailed) {
                try await store.write(batch, from: stale, to: stale, within: nil)
            }
            await #expect(throws: StoreError.writeFailed) {
                try await store.write(batch, from: stored, to: next, within: nil)
            }
            #expect(try await store.database.pool.read(MigrationTests.contents) == empty)
        }
        #expect(try await store.write(good, from: stored, to: next, within: nil) != nil)
        let history = try await IntakeTests.minuteHistory(fixture, Self.metrics[0], from: 0, to: 120)
        #expect(history.buckets.first?.summary?.average == row.mean)
        #expect(try history.gaps == [#require(RecordedGap(gap))])
        #expect(history.recordedThrough == StoreFixture.at(120))
    }

    @Test func `repeated pulls preserve an unfamiliar name beside the four known ones`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.cpu
        let bytes = Data("notRunning\0other".utf8)
        try await fixture.store.database.pool.write { connection in
            try connection.execute(
                sql: "INSERT INTO metric_gap VALUES ('cpu', ?, ?, CAST(? AS TEXT))",
                arguments: [Self.start, Self.start + 30, bytes]
            )
        }
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 40, to: 45, every: 1))
        for reason in MetricsStore.gapReasons {
            let gap = try #require(ObservationGap(from: Self.range.start, to: StoreFixture.at(10), reason: reason))
            await fixture.provider.record(gap, of: source.id)
        }
        try await IntakeTests.pullEveryMinute(fixture, until: 190)
        let history = try await IntakeTests.minuteHistory(fixture, source.metric, from: 0, to: 60)
        #expect(history.gaps.count == 5)
        #expect(history.gaps.first { !$0.reason.isKnown }?.to == StoreFixture.at(30))
        for reason in MetricsStore.gapReasons {
            #expect(history.gaps.contains { $0.reason == .known(reason) })
        }
        let expected = Set(MetricsStore.gapReasons.map { Data($0.rawValue.utf8) } + [bytes])
        let kept = try await fixture.store.database.pool.read(Self.reasons)
        #expect(kept.count == 5 && Set(kept) == expected)
    }
}
