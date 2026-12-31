// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The one stretch in which Sight was not running, so that a chart has a break to draw: 03:25 to 07:41 on the sample
/// day, which every range from a day up reaches and the last hour does not.
struct DemoHistoryGapTests {
    static let from = Past.at(3, 25)
    static let to = Past.at(7, 41)

    /// Metrics that are never known, or only while the battery does one thing, so they are unknown outside the
    /// absence as well.
    static let notAlwaysKnown: Set<MetricName> = [
        BatteryMetric.timeToFull, BatteryMetric.timeToEmpty, BatteryMetric.current, PowerMetric.adapterRating,
    ]

    // MARK: Where it is

    @Test func `it lies in the early hours before the sample day, and is the same for every source`() async throws {
        let metrics = await Past.everyMetric()
        let histories = try await Past.read(metrics, from: Past.at(2, 0), to: Past.at(9, 0), .minute)
        #expect(Set(histories.keys) == Set(metrics))
        for (metric, history) in histories {
            let gap = try #require(history.gaps.first, "\(metric.name.text)")
            #expect(history.gaps == [gap])
            #expect(gap.from == Self.from)
            #expect(gap.to == Self.to)
            #expect(gap.reason == .known(.notRunning))
        }
        #expect(Self.to.timeIntervalSince(Self.from) == 4 * 3600 + 16 * 60)
        // Overnight: it begins after the bot's check at 03:10 and ends before the person's first app opens at 07:58.
        #expect(Self.from > Day.at(3, 10))
        #expect(Self.to < Day.at(7, 58))
    }

    @Test func `every range from a day up has it inside its window, and the last hour does not`() {
        let windows: [TimeInterval] = [86400, 7 * 86400, 30 * 86400]
        for window in windows {
            #expect(Self.from >= Day.now.addingTimeInterval(-window))
            #expect(Self.to <= Day.now)
        }
        #expect(Self.to <= Day.now.addingTimeInterval(-3600))
    }

    @Test func `a read is given the gap only when it overlaps its buckets`() async throws {
        let metric = [MetricID(CPUMetric.usage)]
        // A gap is given when it overlaps a bucket of the read: one that begins as the last bucket ends, or ends as the
        // first begins, does not.
        let cases: [(range: DateInterval, overlaps: Bool)] = [
            (DateInterval(start: Past.at(9, 0), end: Past.at(10, 0)), false),
            (DateInterval(start: Past.at(7, 41), end: Past.at(8, 0)), false),
            (DateInterval(start: Past.at(7, 40), end: Past.at(8, 0)), true),
            (DateInterval(start: Past.at(3, 0), end: Past.at(3, 25)), false),
            (DateInterval(start: Past.at(3, 0), end: Past.at(3, 26)), true),
            (DateInterval(start: Past.at(2, 0), end: Past.at(3, 24)), false),
            (DateInterval(start: Past.at(4, 0), end: Past.at(5, 0)), true),
        ]
        for (range, overlaps) in cases {
            let history = try await Past.read(metric, from: range.start, to: range.end, .minute)
            let gaps = try #require(history[metric[0]]).gaps
            #expect(!gaps.isEmpty == overlaps, "\(range)")
        }
        let hour = try await Past.chartRead(Past.charted, window: 3600, .minute)
        #expect(hour.values.allSatisfy { $0.gaps.isEmpty })
        let quarters = try await Past.read(metric, from: Past.at(7, 31), to: Past.at(7, 45), .quarterHour)
        #expect(quarters[metric[0]]?.gaps.count == 1)
    }

    // MARK: Nothing is served inside it

    @Test func `no minute of it was recorded, for any metric, and the minutes beside it were`() async throws {
        let metrics = await Past.everyMetric()
        let readUnwatched = await Set(Past.everyMetricReadUnwatched())
        #expect(readUnwatched.count < metrics.count)
        let histories = try await Past.read(metrics, from: Past.at(3, 0), to: Past.at(8, 0), .minute)
        for (metric, history) in histories {
            #expect(history.buckets.count == 300)
            for bucket in history.buckets {
                let inside = bucket.start >= Self.from && bucket.start < Self.to
                if inside || !readUnwatched.contains(metric) {
                    #expect(bucket.content == .unknown(.notReported), "\(metric.name.text) at \(bucket.start)")
                } else if !Self.notAlwaysKnown.contains(metric.name) {
                    #expect(bucket.summary != nil, "\(metric.name.text) at \(bucket.start)")
                }
            }
        }
    }

    @Test func `the quarter hours it cuts are partly recorded and the ones it covers are not`() async throws {
        let metric = MetricID(CPUMetric.usage)
        let minutes = try #require(
            try await Past.read([metric], from: Past.at(3, 0), to: Past.at(8, 0), .minute)[metric]
        ).buckets
        let quarters = try #require(
            try await Past.read([metric], from: Past.at(3, 0), to: Past.at(8, 0), .quarterHour)[metric]
        ).buckets
        #expect(quarters.count == 20)
        // 03:15 has ten of its fifteen minutes, 07:30 has four.
        let first = try #require(quarters.first { $0.start == Past.at(3, 15) }?.summary)
        let last = try #require(quarters.first { $0.start == Past.at(7, 30) }?.summary)
        #expect(first.coverage == 10.0 / 15)
        #expect(last.coverage == 4.0 / 15)
        let before = minutes.filter { $0.start >= Past.at(3, 15) && $0.start < Self.from }.compactMap(\.average)
        let after = minutes.filter { $0.start >= Self.to && $0.start < Past.at(7, 45) }.compactMap(\.average)
        #expect(before.count == 10 && after.count == 4)
        #expect(abs(first.average - before.reduce(0, +) / 10) < 1e-12)
        #expect(abs(last.average - after.reduce(0, +) / 4) < 1e-12)
        // Fully inside it: 03:30, 03:45 ... 07:15, sixteen of them, with nothing known.
        let covered = quarters.filter { $0.start >= Past.at(3, 30) && $0.start < Past.at(7, 30) }
        #expect(covered.count == 16)
        #expect(covered.allSatisfy { $0.content == .unknown(.notReported) })
        #expect(quarters.filter(\.isUnknown).count == 16)
    }

    // MARK: Each range shows it

    struct Range: Sendable, CustomTestStringConvertible {
        let name: String
        let window: TimeInterval
        let resolution: HistoryResolution
        /// The buckets of the run in which nothing is known.
        let run: Int

        var testDescription: String {
            name
        }
    }

    static let ranges = [
        Range(name: "24 h", window: 86400, resolution: .minute, run: 256),
        Range(name: "7 d", window: 7 * 86400, resolution: .quarterHour, run: 16),
        Range(name: "30 d", window: 30 * 86400, resolution: .quarterHour, run: 16),
    ]

    @Test(arguments: ranges)
    func `a chart over the range has one run of unknown buckets, inside it, where the gap is`(
        range: Range
    ) async throws {
        let histories = try await Past.chartRead(Past.charted, window: range.window, range.resolution)
        for metric in Past.charted {
            let history = try #require(histories[metric])
            let unknown = history.buckets.indices.filter { history.buckets[$0].isUnknown }
            // One run, with no known bucket in it, and known ones on each side.
            #expect(unknown.count == range.run, "\(metric.name.text)")
            let first = try #require(unknown.first)
            let last = try #require(unknown.last)
            #expect(last - first + 1 == range.run)
            #expect(first > 0 && last < history.buckets.count - 1)
            #expect(history.buckets[first].start >= Self.from)
            #expect(history.buckets[last].start.addingTimeInterval(range.resolution.interval) <= Self.to)
            #expect(history.buckets[first - 1].summary != nil && history.buckets[last + 1].summary != nil)
            // The gap is there to be read as well.
            #expect(history.gaps.map(\.reason) == [.known(.notRunning)])
        }
    }

    @Test func `the last hour has none: every bucket of it is known and no gap touches it`() async throws {
        let histories = try await Past.read(
            Past.everyMetric(),
            from: Day.now.addingTimeInterval(-3600),
            to: Day.now,
            .minute
        )
        for (metric, history) in histories {
            #expect(history.gaps.isEmpty, "\(metric.name.text)")
            #expect(history.buckets.count == 60)
            if !Self.notAlwaysKnown.contains(metric.name) {
                #expect(history.buckets.allSatisfy { $0.summary != nil }, "\(metric.name.text)")
            }
        }
        // As the hour provider says of the hour it serves.
        #expect(await Hour.atNow.gaps(of: "cpu", since: .distantPast).isEmpty)
    }
}
