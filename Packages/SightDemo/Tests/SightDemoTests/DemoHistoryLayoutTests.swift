// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The demo history is laid out as the metrics store lays out what it has recorded, so the charts treat it as they
/// treat live history (docs/engineering/store.md §2, views.md §8.2). Demo mode cannot import the store, so a test
/// reads the store's own source for the figures that would drift, in the style of `DemoVitalsCoverageTests`.
struct DemoHistoryLayoutTests {
    /// A range a chart asks for: its window, the resolution it reads first and how many buckets that is, from the
    /// table in views.md §8.2: the window and one bucket before it, which is one bucket more when the end of the read
    /// falls inside a bucket. "Now", 10:02, is on a minute's edge and inside a quarter hour.
    struct ChartRange: Sendable, CustomTestStringConvertible {
        let name: String
        let window: TimeInterval
        let resolution: HistoryResolution
        /// The buckets when a read ends at "now", and when it ends on the edge of a bucket before it.
        let atNow: Int
        let onEdge: Int

        var testDescription: String {
            name
        }
    }

    static let ranges = [
        ChartRange(name: "24 h", window: 86400, resolution: .minute, atNow: 1441, onEdge: 1441),
        ChartRange(name: "7 d", window: 7 * 86400, resolution: .quarterHour, atNow: 674, onEdge: 673),
        ChartRange(name: "30 d", window: 30 * 86400, resolution: .quarterHour, atNow: 2882, onEdge: 2881),
    ]

    // MARK: The store's numbers

    /// The text of a source file of the store, which this test target cannot import.
    static func storeSource(_ file: String) throws -> String {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightDemoTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightDemo
            .deletingLastPathComponent() // Packages
            .appending(path: "SightStore/Sources/SightStore/\(file)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// The time of the kind that the store's source names in `let <name> = KeptRecord.<kind>`, in seconds.
    static func retention(_ name: String, in text: String) throws -> TimeInterval {
        let pattern = try NSRegularExpression(pattern: "let " + name + #" = KeptRecord\.(\w+)\n"#)
        let match = try #require(pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)))
        let named = try #require(Range(match.range(at: 1), in: text).map { String(text[$0]) })
        let kind = try #require(KeptRecord.allCases.first { named == "\($0)" })
        return TimeInterval(kind.time.components.seconds)
    }

    @Test func `its tiers are kept as long as the store keeps them`() throws {
        let text = try Self.storeSource("StoreRetention.swift")
        #expect(try Self.retention("minuteRecord", in: text) == DemoHistory.minuteRetention)
        #expect(try Self.retention("quarterHourRecord", in: text) == DemoHistory.quarterHourRetention)
        #expect(try Self.retention("hourRecord", in: text) == DemoHistory.hourRetention)
    }

    @Test func `one read returns as many buckets as the store's does`() throws {
        let text = try Self.storeSource("MetricsStore+History.swift")
        let pattern = try NSRegularExpression(pattern: #"var bucketLimit: Int \{\s*(\d+)\s*\}"#)
        let match = try #require(pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)))
        let limit = try #require(Range(match.range(at: 1), in: text).flatMap { Int(text[$0]) })
        #expect(Past.atNow.bucketLimit == limit)
        #expect(DemoHistory.bucketLimit == limit)
    }

    @Test func `the store's tiers are the demo's resolutions`() {
        #expect(HistoryResolution.allCases.map(\.seconds) == [60, 900, 3600])
        #expect(DemoHistory.minuteRetention == 48 * 3600)
        #expect(DemoHistory.quarterHourRetention == 31 * 86400)
        #expect(DemoHistory.hourRetention == 365 * 86400)
        // The demo records what its quarter-hour tier keeps, so a month's chart and the bucket before it are there.
        #expect(DemoHistory.recordedDuration >= 30 * 86400 + 900)
    }

    // MARK: A bucket for every step

    @Test(arguments: ranges)
    func `a chart's range holds a bucket for every step, on the store's grid`(range: ChartRange) async throws {
        let metrics = Past.charted
        let histories = try await Past.chartRead(metrics, window: range.window, range.resolution)
        #expect(Set(histories.keys) == Set(metrics))
        let interval = range.resolution.interval
        let start = Day.now.addingTimeInterval(-range.window - interval)
        for metric in metrics {
            let history = try #require(histories[metric])
            #expect(history.metric == metric)
            #expect(history.resolution == range.resolution)
            #expect(history.buckets.count == range.atNow)
            // From the bucket that holds the range's start to the one that holds the instant before its end.
            #expect(history.buckets.first?.start == range.resolution.bucketStart(containing: start))
            let last = try #require(history.buckets.last)
            #expect(last.start.addingTimeInterval(interval) >= Day.now)
            #expect(last.start < Day.now)
            #expect(history.buckets.map(\.start) == range.resolution.bucketStarts(covering: DateInterval(
                start: start,
                end: Day.now
            )))
            for (earlier, later) in zip(history.buckets, history.buckets.dropFirst()) {
                #expect(later.start.timeIntervalSince(earlier.start) == interval)
            }
            #expect(history.buckets
                .allSatisfy { $0.start.timeIntervalSince1970.truncatingRemainder(dividingBy: interval) == 0 })
        }
    }

    @Test(arguments: ranges)
    func `a range that ends inside a bucket has one bucket more than one that ends on its edge`(
        range: ChartRange
    ) async throws {
        let interval = range.resolution.interval
        let edge = range.resolution.bucketStart(containing: Day.now)
        let start = edge.addingTimeInterval(-range.window - interval)
        let onEdge = try await Past.read(Past.charted, from: start, to: edge, range.resolution)
        let inside = try await Past.read(Past.charted, from: start, to: edge.addingTimeInterval(7), range.resolution)
        for metric in Past.charted {
            #expect(onEdge[metric]?.buckets.count == range.onEdge)
            #expect(inside[metric]?.buckets.count == range.onEdge + 1)
        }
    }

    @Test func `a read that is too large is refused as the store refuses it, and the next tier takes it`(
    ) async throws {
        let week = Past.charted
        let start = Day.now.addingTimeInterval(-7 * 86400 - 60)
        await #expect(throws: HistoryReadError.rangeTooLarge(buckets: 10081, limit: 10000)) {
            try await Past.read(week, from: start, to: Day.now, .minute)
        }
        let quarters = try await Past.read(week, from: start, to: Day.now, .quarterHour)
        #expect(quarters.values.allSatisfy { $0.buckets.count == 673 })
        // Ten thousand is the most, and a year of hours fits.
        let limit = try await Past.read(week, from: Day.now.addingTimeInterval(-10000 * 60), to: Day.now, .minute)
        #expect(limit.values.allSatisfy { $0.buckets.count == 10000 })
        await #expect(throws: HistoryReadError.rangeTooLarge(buckets: 10001, limit: 10000)) {
            try await Past.read(week, from: Day.now.addingTimeInterval(-10001 * 60), to: Day.now, .minute)
        }
        let hours = try await Past.read(week, from: Day.now.addingTimeInterval(-365 * 86400), to: Day.now, .hour)
        #expect(hours.values.allSatisfy { $0.buckets.count == 8761 })
    }

    @Test func `an empty range holds no buckets, and still answers every metric`() async throws {
        let none = try await Past.read(Past.charted, from: Day.now, to: Day.now, .minute)
        #expect(none.count == Past.charted.count)
        #expect(none.values.allSatisfy { $0.buckets.isEmpty && $0.gaps.isEmpty })
    }

    // MARK: What each tier keeps

    @Test func `a bucket older than its tier keeps is unknown, as one the store has deleted is`() async throws {
        let metric = MetricID(CPUMetric.usage)
        // Minutes are kept 48 hours: five days of them is 7,201 buckets, and only the newest two days are there.
        let days = try await Past.read([metric], from: Day.now.addingTimeInterval(-5 * 86400), to: Day.now, .minute)
        let minutes = try #require(days[metric]).buckets
        let cut = Day.now.addingTimeInterval(-DemoHistory.minuteRetention)
        #expect(minutes.count == 7200)
        for bucket in minutes where bucket.start < cut {
            #expect(bucket.content == .unknown(.notReported))
        }
        #expect(minutes.first { $0.start == cut }?.summary != nil)
        #expect(minutes.last { $0.start < cut }?.content == .unknown(.notReported))
        // The quarter hours before them are there down to where the demo begins to record, inside the bottom of that
        // tier, and none before it is.
        let month = try await Past.read(
            [metric],
            from: Day.now.addingTimeInterval(-40 * 86400),
            to: Day.now,
            .quarterHour
        )
        let quarters = try #require(month[metric]).buckets
        let recordedSince = DemoHistory(vitals: DemoVitals(now: Day.now)).recordedSince
        #expect(recordedSince >= Day.now.addingTimeInterval(-DemoHistory.quarterHourRetention))
        #expect(quarters.filter { $0.start < recordedSince }.allSatisfy { $0.content == .unknown(.notReported) })
        #expect(quarters.first { $0.start >= recordedSince }?.summary != nil)
        // And the hours, which the store keeps a year, reach back as far as the demo records.
        let year = try await Past.read([metric], from: Day.now.addingTimeInterval(-60 * 86400), to: Day.now, .hour)
        let hours = try #require(year[metric]).buckets
        let oldest = try #require(hours.first { $0.summary != nil })
        #expect(oldest.start == DemoHistory(vitals: DemoVitals(now: Day.now)).recordedSince)
        #expect(Day.now.timeIntervalSince(oldest.start) >= 30 * 86400)
        #expect(hours.filter { $0.start < oldest.start }.allSatisfy { $0.content == .unknown(.notReported) })
    }

    @Test func `the demo records thirty days and the bucket before them, but for the one absence`() async throws {
        let histories = try await Past.chartRead(Past.charted, window: 30 * 86400, .quarterHour)
        for metric in Past.charted {
            let buckets = try #require(histories[metric]).buckets
            #expect(buckets.first?.summary != nil, "\(metric.name.text): the bucket before the window")
            #expect(buckets.last?.summary != nil, "\(metric.name.text): the quarter hour in progress")
            // The sixteen quarter hours that Sight was not running through are the only ones with nothing known.
            #expect(buckets.count(where: \.isUnknown) == 16, "\(metric.name.text)")
        }
    }

    // MARK: What a bucket holds

    @Test func `every bucket holds what the store's would: a summary that agrees with itself, or nothing known`(
    ) async throws {
        let metrics = await Past.everyMetric()
        let minutes = try await Past.read(
            metrics,
            from: Past.at(0, 0, daysBefore: 1),
            to: Day.now,
            .minute
        )
        let quarters = try await Past.read(metrics, from: Past.at(0, 0, daysBefore: 7), to: Day.now, .quarterHour)
        for histories in [minutes, quarters] {
            #expect(Set(histories.keys) == Set(metrics))
            for (metric, history) in histories {
                for bucket in history.buckets {
                    switch bucket.content {
                    case let .summary(summary):
                        let slack = 1e-9 * max(1, abs(summary.maximum))
                        #expect(summary.minimum - slack <= summary.average, "\(metric.name.text)")
                        #expect(summary.average <= summary.maximum + slack, "\(metric.name.text)")
                        #expect(summary.minimum <= summary.last && summary.last <= summary.maximum)
                        #expect(summary.coverage > 0 && summary.coverage <= 1)
                        #expect([summary.average, summary.minimum, summary.maximum, summary.last]
                            .allSatisfy { $0.isFinite })
                    case .noReadDue:
                        Issue
                            .record(
                                "\(metric.name.text) has a bucket in which no read was due, which no source here has"
                            )
                    case .unknown:
                        break
                    }
                }
            }
        }
    }

    @Test func `a minute's coverage is the share of its reads that were known, and a quarter hour's of its minutes`(
    ) async throws {
        let metrics = [MetricID(CPUMetric.usage), MetricID(BatteryMetric.timeToEmpty)]
        let day = try await Past.read(
            metrics,
            from: Past.at(12, 0, daysBefore: 1),
            to: Past.at(12, 30, daysBefore: 1),
            .minute
        )
        let usage = try #require(day[metrics[0]]).buckets
        #expect(usage.count == 30)
        #expect(usage.allSatisfy { $0.summary?.coverage == 1 })
        // The time left is known only while the Mac runs on its battery: at noon on a working day it does.
        #expect(try #require(day[metrics[1]]).buckets.allSatisfy { $0.summary != nil || $0.isUnknown })
    }

    // MARK: Metrics

    @Test func `a metric demo mode does not serve gets a history of unknown buckets, as an unrecorded one does`(
    ) async throws {
        let unserved = MetricID("cpu.temperature")
        let served = MetricID(CPUMetric.usage)
        let histories = try await Past.read(
            [unserved, served, unserved],
            from: Past.at(9, 0),
            to: Past.at(9, 10),
            .minute
        )
        #expect(Set(histories.keys) == [unserved, served])
        let none = try #require(histories[unserved])
        #expect(none.buckets.count == 10)
        #expect(none.buckets.allSatisfy { $0.content == .unknown(.notReported) })
        #expect(none.gaps.isEmpty)
        #expect(none.recordedThrough == histories[served]?.recordedThrough)
        #expect(try await Past.read([], from: Past.at(9, 0), to: Past.at(9, 10), .minute).isEmpty)
    }

    @Test func `the recorded metrics with a name come with their instances`() async throws {
        let cores = try await Past.atNow.metrics(named: CPUMetric.coreUsage)
        #expect(cores == (0 ..< 12).map { MetricID(CPUMetric.coreUsage, instance: .index($0)) })
        let interfaces = try await Past.atNow.metrics(named: NetworkMetrics.interfaceReceivedRate)
        #expect(interfaces.count == 2)
        #expect(interfaces.allSatisfy { $0.name == NetworkMetrics.interfaceReceivedRate && $0.instance != nil })
        #expect(try await Past.atNow.metrics(named: CPUMetric.usage) == [MetricID(CPUMetric.usage)])
        #expect(try await Past.atNow.metrics(named: "cpu.temperature").isEmpty)
        // Every metric the hour serves has history, and nothing else does.
        var named = Set<MetricID>()
        for name in await Set(Past.everyMetric().map(\.name)) {
            try await named.formUnion(Past.atNow.metrics(named: name))
        }
        #expect(await named == Set(Past.everyMetric()))
    }
}
