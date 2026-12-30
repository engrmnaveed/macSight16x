// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import SightVitals
import Testing

/// Values in the vitals' tables that Sight never wrote (store.md §11). What is read of them may cost history, never the
/// app, and nothing says what a row held.
///
/// Each case runs in a process of its own. A reader that trusts a value ends its process, so a case that fails that way
/// fails alone, and what the process printed can be looked through.
struct HurtVitalsTests {
    /// What another program can put in any column that is not one of the schema's own checks: text, bytes, and numbers
    /// that no clock and no reading gives.
    static let values = ["'\(HurtVitals.text)'", "x'ff'", "1e300", "-1e300", "9e999", "9223372036854775807"]

    /// What is kept of a case's process.
    static let printed: [any PartialKeyPath<ExitTest.Result> & Sendable] = [\.standardErrorContent]

    /// Looks through what a case's process printed. `nil` is one that did not end by itself, which has failed already.
    static func expectNothingPrinted(_ result: ExitTest.Result?) {
        let printed = Data(result?.standardErrorContent ?? [])
        #expect(printed.range(of: Data(HurtVitals.text.utf8)) == nil, "no text of a row is printed")
    }

    // MARK: - How far the jobs got

    @Test(arguments: [
        "pulled_through", "moved_through", "downsampled_through", "retained_on", "retention_reference",
        "clock_last_store_time", "clock_skew",
    ])
    func `where the row of how far the jobs got is hurt, the file is refused and left as it was`(
        column: String
    ) async {
        let result = await #expect(processExitsWith: .success, observing: Self.printed) { [column = column as String] in
            for value in HurtVitalsTests.values {
                try await HurtVitalsTests.expectRefused("UPDATE metric_progress SET \(column) = \(value)")
            }
        }
        Self.expectNothingPrinted(result)
    }

    @Test func `where that row is gone, the file is refused and left as it was`() async throws {
        try await Self.expectRefused("DELETE FROM metric_progress")
    }

    /// Opens a file as a start does, and goes on as the app would if it opened.
    static func expectRefused(_ change: String) async throws {
        let file = try await HurtVitals.make(change)
        let before = try LeftRecord.contents(of: file.folder.url)
        await #expect(throws: StoreError.failedIntegrityCheck, "\(change)") {
            let store = try await file.open()
            try await store.pull(from: ScriptedProvider(clock: HurtVitals.clock()))
            try await store.retainIfDue(at: HurtVitals.day + 86400)
            _ = try await store.recordedThrough()
            try await store.eraseAll()
        }
        #expect(try LeftRecord.contents(of: file.folder.url) == before, "\(change)")
    }

    // MARK: - The history

    /// A table's columns, and what may stand in them though the file passes every check.
    struct Table: Sendable, Codable, CustomTestStringConvertible {
        let name: String
        let row: String
        let columns: [String: [String]]
        let resolution: HistoryResolution
        /// How many of the metric's 25 minutes the coarse rows count all the same.
        let counted: Int
        /// Whether the metric's chart is told that its history could not be read. A row that is no longer of the metric
        /// does not tell, nor does a gap.
        var costsTheChart = true

        var testDescription: String {
            "\(name): \(columns.keys.sorted().joined(separator: ", "))"
        }

        static let figures = Dictionary(uniqueKeysWithValues: ["mean", "lowest", "highest", "latest"].map {
            ($0, ["'\(HurtVitals.text)'", "x'ff'", "9e999", "-9e999"])
        })
        static let counts = Dictionary(uniqueKeysWithValues: ["readings", "unknown"].map {
            ($0, ["'\(HurtVitals.text)'", "x'ff'", "1e300", "9223372036854775807"])
        })
        static let minutes = figures.merging(counts) { $1 }

        static let all = [
            Table(
                name: "metric_1m", row: "series = 1 AND start = \(HurtVitals.day + 60)", columns: minutes,
                resolution: .minute, counted: 24
            ),
            Table(
                name: "metric_1m_recent", row: "series = 1 AND start = \(HurtVitals.day + 6 * 3600 + 60)",
                columns: minutes, resolution: .minute, counted: 24
            ),
            Table(name: "metric_15m", row: "series = 1", columns: figures, resolution: .quarterHour, counted: 25),
            Table(name: "metric_1h", row: "series = 1", columns: figures, resolution: .hour, counted: 25),
            Table(
                name: "metric_gap", row: "source = 'cpu'",
                columns: ["finish": ["'\(HurtVitals.text)'", "x'ff'", "9e999", "1e300"]],
                resolution: .minute, counted: 25, costsTheChart: false
            ),
            Table(
                name: "metric_gap", row: "source = 'cpu'", columns: ["start": ["-9e999", "-1e300"]],
                resolution: .minute, counted: 25, costsTheChart: false
            ),
            Table(name: "metric_series", row: "id = 1", columns: ["source": ["x'ff'"]], resolution: .hour, counted: 25),
        ] + ofNoBucketOrSeries

        /// A start between two buckets: the first quarter of an hour of the day has fifteen minutes, and gets one more.
        /// And a row that names a series that is not there.
        static let ofNoBucketOrSeries = [
            // Outside every range that is read. It may not say which day comes next either, once the others are gone.
            Table(
                name: "metric_1m", row: "series = 1 AND start = \(HurtVitals.day + 60)",
                columns: ["start": ["'\(HurtVitals.text)'", "x'ff'", "1e300", "-9223372036854775808"]],
                resolution: .minute, counted: 24, costsTheChart: false
            ),
            Table(
                name: "metric_1m", row: "series = 1 AND start = \(HurtVitals.day + 19 * 60)",
                columns: ["start": ["\(HurtVitals.day + 30)", "\(HurtVitals.day + 19 * 60).5"]],
                resolution: .minute, counted: 24
            ),
            Table(
                name: "metric_1m_recent", row: "series = 1 AND start = \(HurtVitals.day + 6 * 3600 + 60)",
                columns: ["start": ["\(HurtVitals.day + 30)"]], resolution: .minute, counted: 24
            ),
            Table(
                name: "metric_15m", row: "series = 1", columns: ["start": ["\(HurtVitals.day - 86400 + 60)"]],
                resolution: .quarterHour, counted: 25
            ),
            Table(
                name: "metric_1h", row: "series = 1", columns: ["start": ["\(HurtVitals.day - 86400 + 900)"]],
                resolution: .hour, counted: 25
            ),
            Table(
                name: "metric_1m_recent", row: "series = 1 AND start = \(HurtVitals.day + 6 * 3600 + 60)",
                columns: ["series": ["999", "'\(HurtVitals.text)'", "x'ff'", "1e300"]],
                resolution: .minute, counted: 24, costsTheChart: false
            ),
            Table(
                name: "metric_series", row: "id = 1", columns: ["id": ["77"]],
                resolution: .minute, counted: 0, costsTheChart: false
            ),
        ]
    }

    @Test(arguments: Table.all)
    func `a hurt row costs its metric the chart at the most, and the day's work only that row`(table: Table) async {
        let result = await #expect(processExitsWith: .success, observing: Self.printed) { [table = table as Table] in
            for (column, values) in table.columns {
                for value in values {
                    try await HurtVitalsTests.expectLeftOut(
                        "UPDATE \(table.name) SET \(column) = \(value) WHERE \(table.row)", of: table
                    )
                }
            }
        }
        Self.expectNothingPrinted(result)
    }

    static func expectLeftOut(_ change: String, of table: Table) async throws {
        let file = try await HurtVitals.make(change)
        let clock = HurtVitals.clock()
        let store = try await file.open(clock)
        let (hurt, sound) = (HurtVitals.hurt.metric, HurtVitals.sound.metric)
        let read = try await store.history(of: [hurt, sound], in: HurtVitals.range, resolution: table.resolution)
        #expect((read[hurt] == nil) == table.costsTheChart, "\(change): whether its chart is told")
        #expect(read[sound]?.buckets.contains { $0.summary != nil } == true, "\(change): the other metric's is whole")
        #expect(try await store.recordedThrough() == HurtVitals.range.end, "\(change)")

        try await HurtVitals.pullThreeDays(store, clock)
        let progress = try await store.loadedProgress()
        #expect(progress.movedThrough == HurtVitals.day + 3 * 86400 + 6 * 3600, "\(change)")
        #expect(progress.downsampledThrough == HurtVitals.day + 3 * 86400, "\(change)")
        #expect(try await HurtVitals.overdue(in: store, at: clock.wall) == 0, "\(change)")
        #expect(try await HurtVitals.minutesCounted(in: store, of: 1) == table.counted, "\(change)")
        #expect(try await HurtVitals.minutesCounted(in: store, of: 2) == 25, "\(change)")
        #expect(await store.close())
    }

    @Test func `an instance whose columns are hurt is left out of the recorded metrics`() async {
        let result = await #expect(processExitsWith: .success, observing: Self.printed) {
            let file = try await HurtVitals.make("""
            INSERT INTO metric_series (source, name, instance_kind, instance_index, instance_text) VALUES
              ('network', 'network.received', 1, '\(HurtVitals.text)', ''), ('network', 'network.received', 1, 4, ''),
              ('network', 'network.received', 2, 0, x'ff')
            """)
            let store = try await file.open()
            #expect(try await store.metrics(named: "network.received") == [
                MetricID("network.received", instance: .index(4)),
            ])
            #expect(await store.close())
        }
        Self.expectNothingPrinted(result)
    }

    /// Before the first day is downsampled, the day of the earliest minute is asked for.
    @Test func `a minute that no clock gives does not say which day to downsample first`() async {
        let result = await #expect(processExitsWith: .success, observing: Self.printed) {
            let file = try await HurtVitals.make("""
            UPDATE metric_progress SET downsampled_through = NULL;
            INSERT INTO metric_1m VALUES (1, -9223372036854775808, 1, 1, 1, 1, 1, 0),
              (1, '\(HurtVitals.text)', 1, 1, 1, 1, 1, 0), (1, -9e999, 1, 1, 1, 1, 1, 0);
            INSERT INTO metric_1m_recent VALUES (-9223372036854775808, 1, 1, 1, 1, 1, 1, 0),
              (x'ff', 1, 1, 1, 1, 1, 1, 0)
            """)
            let store = try await file.open()
            _ = try await store.loadedProgress()
            try await store.downsampleIfDue(at: HurtVitals.day + 2 * 86400)
            #expect(try await store.loadedProgress().downsampledThrough == HurtVitals.day + 86400)
            #expect(try await HurtVitals.minutesCounted(in: store, of: 1) == 25)
            #expect(await store.close())
        }
        Self.expectNothingPrinted(result)
    }
}

// MARK: - While Sight runs

extension HurtVitalsTests {
    @Test(arguments: ["UPDATE metric_progress SET pulled_through = 'text'", "DELETE FROM metric_progress"])
    func `a row that is hurt while the store is open fails what reads it, until the vitals are erased`(
        change: String
    ) async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 600, every: 5))
        fixture.clock.advance(by: 310)
        try await fixture.store.pull(from: fixture.provider)
        try await fixture.store.database.pool.write { try $0.execute(sql: change) }
        fixture.clock.advance(by: 60)
        await #expect(throws: StoreError.writeFailed) { try await fixture.store.pull(from: fixture.provider) }
        await #expect(throws: HistoryReadError.readFailed) { try await fixture.store.recordedThrough() }

        #expect(try await fixture.store.eraseAll() == .erased)
        fixture.clock.advance(by: 60)
        try await fixture.store.pull(from: fixture.provider)
        #expect(try await fixture.store.recordedThrough() == StoreFixture.at(420))
        await fixture.store.close()
        #expect(try await fixture.reopened().recordedThrough() == StoreFixture.at(420), "and the next start opens it")
    }

    /// The last times that the row may hold. Going on from them, the store would be past them a moment later.
    static let farthest = """
    UPDATE metric_progress SET clock_last_store_time = 253402300799, retention_reference = 253402300799
    """

    @Test func `a store time at the end of all times stops no pull and no erase`() async throws {
        let file = try await HurtVitals.make(Self.farthest)
        let clock = HurtVitals.clock()
        for _ in 1 ... 3 {
            let store = try await file.open(clock)
            let provider = ScriptedProvider(clock: clock)
            for _ in 0 ..< 24 {
                clock.advance(by: 3600)
                try await store.pull(from: provider)
            }
            #expect(await store.close())
        }
        let store = try await file.open(clock)
        let progress = try await store.loadedProgress()
        #expect(progress.clock.lastStoreTime == clock.wall.timeIntervalSince1970, "store time is the Mac's again")
        #expect(progress.downsampledThrough == HurtVitals.day + 3 * 86400)
        #expect(try await HurtVitals.minutesCounted(in: store, of: 1) == 25)
        let dayBefore = try await store.database.pool.read { connection in
            try Int.fetchOne(
                connection, sql: "SELECT count(*) FROM metric_15m WHERE start < ?", arguments: [HurtVitals.day]
            )
        }
        #expect(dayBefore == 2, "and what is not old is kept")
        #expect(try await store.eraseAll() == .erased)
        #expect(await store.close())
        let next = try await file.open(clock)
        try await next.pull(from: ScriptedProvider(clock: clock))
        #expect(await next.close())
    }

    /// Before the first pull has read the row, nothing else says where the store stands.
    @Test(arguments: ["UPDATE metric_progress SET pulled_through = 'text'", "DELETE FROM metric_progress", farthest])
    func `an erase goes by nothing that the row says`(change: String) async throws {
        let file = try await HurtVitals.make("SELECT 1")
        let clock = HurtVitals.clock()
        let store = try await file.open(clock)
        try await store.database.pool.write { try $0.execute(sql: change) }
        #expect(try await store.eraseAll() == .erased)
        // Past the first quarter of an hour after a start, in which a pull saves the clock alone.
        clock.advance(by: 16 * 60)
        try await store.pull(from: ScriptedProvider(clock: clock))
        #expect(await store.close())
        let next = try await file.open(clock)
        #expect(try await next.recordedThrough() == HurtVitals.range.end.addingTimeInterval(16 * 60))
        #expect(await next.close())
    }

    /// What a day's page is told of the clock comes from the same row.
    @Test(arguments: ["'\(HurtVitals.text)'", "1e300"])
    func `a day is not read by a clock that no clock gives`(skew: String) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.damage("UPDATE metric_progress SET clock_skew = \(skew)")
        await #expect(throws: FlowReadError.self) { try await fixture.store.frame(ofDayFrom: Made.time(0)) }
    }

    /// A file that the store wrote is one it opens again, whatever the Mac's clock said.
    @Test func `a time that would not be read again is not written`() async throws {
        let fixture = try await StoreFixture()
        fixture.clock.setWall(Date(timeIntervalSince1970: 1e12))
        await #expect(throws: StoreError.writeFailed) { try await fixture.store.pull(from: fixture.provider) }
        await fixture.store.close()
        fixture.clock.setWall(StoreFixture.midnight)
        let store = try await fixture.reopened()
        try await store.pull(from: fixture.provider)
        #expect(try await store.recordedThrough() == StoreFixture.midnight)
    }
}
