// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// The demo history as the tests read it. "Now" is 10:02 UTC on the copy guide's Wednesday, as everywhere else.
enum Past {
    /// A provider whose clock stands at the sample day's "now". No test moves this clock.
    static let atNow = DemoHistoryProvider(scenario: Day.scenario, clock: DemoClock(start: Day.now))

    /// Seven of the nine lines System draws: processor, memory, the network's two, the disk's two and the battery. The
    /// GPU's behaves as these do, and the hottest sensor's has nothing from before the hour, which tests of its own
    /// check.
    static let charted: [MetricID] = [
        MetricID(CPUMetric.usage), MetricID(MemoryMetric.usedShare), MetricID(NetworkMetrics.receivedRate),
        MetricID(NetworkMetrics.sentRate), MetricID(DiskIOMetrics.readRate), MetricID(DiskIOMetrics.writeRate),
        MetricID(BatteryMetric.charge),
    ]

    /// The seconds in a day.
    static let day: TimeInterval = 86400

    /// Every metric demo mode serves, in a fixed order.
    static func everyMetric() async -> [MetricID] {
        var all: [MetricID] = []
        for source in Hour.intervals.keys.sorted(by: { $0.text < $1.text }) {
            all += await Hour.atNow.metrics(of: source).sorted {
                DemoVitalsNoMacTests.key($0) < DemoVitalsNoMacTests.key($1)
            }
        }
        return all
    }

    /// Every metric whose source is read while nobody looks as well, so its history goes back past the hour.
    static func everyMetricReadUnwatched() async -> [MetricID] {
        var all: [MetricID] = []
        for metric in await everyMetric() {
            if let source = await source(of: metric), !Hour.readOnlyWhileWatched.contains(source) {
                all.append(metric)
            }
        }
        return all
    }

    /// The instance of the startup volume, which has most of the disk space metrics' interest.
    static func startupVolume() async throws -> MetricInstance {
        let facts = try await Hour.facts(DiskSpaceFacts.self)
        return try #require(facts.volumes.first { $0.isStartup == .known(true) }?.instance)
    }

    /// The source of a metric that demo mode serves.
    static func source(of metric: MetricID) async -> MetricSourceID? {
        for source in Hour.intervals.keys where await Hour.atNow.metrics(of: source).contains(metric) {
            return source
        }
        return nil
    }

    /// The history of some metrics from `start` to `end` at a resolution.
    static func read(
        _ metrics: [MetricID],
        from start: Date,
        to end: Date,
        _ resolution: HistoryResolution,
        using provider: DemoHistoryProvider = atNow
    ) async throws -> [MetricID: RecordedHistory] {
        try await provider.history(of: metrics, in: DateInterval(start: start, end: end), resolution: resolution)
    }

    /// What a chart of a range asks for: the window and one bucket before it, up to "now".
    static func chartRead(
        _ metrics: [MetricID],
        window: TimeInterval,
        _ resolution: HistoryResolution,
        using provider: DemoHistoryProvider = atNow
    ) async throws -> [MetricID: RecordedHistory] {
        try await read(
            metrics,
            from: Day.now.addingTimeInterval(-window - resolution.interval),
            to: Day.now,
            resolution,
            using: provider
        )
    }

    /// A time on the sample day, or on an earlier one (`daysBefore`), in UTC.
    static func at(_ hour: Int, _ minute: Int, daysBefore: Int = 0) -> Date {
        Day.at(hour, minute).addingTimeInterval(-TimeInterval(daysBefore) * day)
    }

    /// A UTC calendar, which `Day` reads clock times in.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

extension HistoryBucket {
    /// The summary's average, or `nil` when the bucket holds none.
    var average: Double? {
        summary?.average
    }

    /// Whether nothing is known in the bucket because it was not read or not recorded.
    var isUnknown: Bool {
        if case .unknown = content {
            return true
        }
        return false
    }
}
