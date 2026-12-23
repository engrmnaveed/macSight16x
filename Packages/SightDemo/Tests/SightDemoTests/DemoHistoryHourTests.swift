// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The last hour of the history is the hour the demo vitals provider serves, bucketed as the store buckets what the
/// sampler read, so a chart meets the hour with no step (docs/engineering/architecture.md §15.1).
struct DemoHistoryHourTests {
    /// What the store would hold for each minute of some points, worked out here from the points alone: the mean,
    /// lowest, highest and last of the known ones, and the share that were known.
    static func minutes(of points: [MetricPoint]) -> [Date: HistoryBucket.Content] {
        var byMinute: [Date: [MetricPoint]] = [:]
        for point in points {
            byMinute[HistoryResolution.minute.bucketStart(containing: point.time), default: []].append(point)
        }
        return byMinute.mapValues { points in
            let known = points.compactMap(\.value.knownValue)
            guard !known.isEmpty else { return .unknown(.notReported) }
            return .summary(BucketSummary(
                average: known.reduce(0, +) / Double(known.count),
                minimum: known.min() ?? 0,
                maximum: known.max() ?? 0,
                last: known.last ?? 0,
                coverage: Double(known.count) / Double(points.count)
            ))
        }
    }

    /// The first minute of the hour that is whole in it: 09:03. The minute before it, 09:02, has the hour's last 59
    /// seconds and the read at 09:02:00, which is an hour old and no longer served.
    static let wholeFrom = Past.at(9, 3)

    @Test func `its last hour is the sample hour, minute for minute, for every metric`() async throws {
        let metrics = await Past.everyMetric()
        let histories = try await Past.read(metrics, from: Self.wholeFrom, to: Day.now, .minute)
        for metric in metrics {
            let history = try #require(histories[metric])
            let expected = await Self.minutes(of: Hour.atNow.points(of: metric, since: .distantPast))
            #expect(history.buckets.count == 59)
            for bucket in history.buckets {
                #expect(bucket.content == expected[bucket.start], "\(metric.name.text) at \(bucket.start)")
            }
        }
    }

    @Test func `the quarter hours of the hour are the means of its minutes, as the store makes them`() async throws {
        let metrics = await Past.everyMetric()
        let histories = try await Past.read(metrics, from: Past.at(9, 15), to: Past.at(10, 0), .quarterHour)
        for metric in metrics {
            let history = try #require(histories[metric])
            let expected = await Self.minutes(of: Hour.atNow.points(of: metric, since: .distantPast))
            #expect(history.buckets.map(\.start) == [Past.at(9, 15), Past.at(9, 30), Past.at(9, 45)])
            for bucket in history.buckets {
                let minutes = (0 ..< 15).map { expected[bucket.start.addingTimeInterval(Double($0) * 60)] }
                let summaries = minutes.compactMap { content -> BucketSummary? in
                    if case let .summary(summary) = content {
                        return summary
                    }
                    return nil
                }
                guard let last = summaries.last else {
                    #expect(bucket.content == .unknown(.notReported), "\(metric.name.text)")
                    continue
                }
                let mean = summaries.reduce(0) { $0 + $1.average } / Double(summaries.count)
                #expect(bucket.content == .summary(BucketSummary(
                    average: mean,
                    minimum: summaries.map(\.minimum).min() ?? 0,
                    maximum: summaries.map(\.maximum).max() ?? 0,
                    last: last.last,
                    coverage: Double(summaries.count) / 15
                )), "\(metric.name.text) at \(bucket.start)")
            }
        }
    }

    // MARK: Where it ends

    @Test func `it is recorded through the last whole minute, and the buckets in progress are partial`(
    ) async throws {
        let metrics = Past.charted
        let minutes = try await Past.read(metrics, from: Past.at(9, 58), to: Past.at(10, 15), .minute)
        let quarters = try await Past.read(metrics, from: Past.at(9, 45), to: Past.at(10, 15), .quarterHour)
        let hours = try await Past.read(metrics, from: Past.at(9, 0), to: Past.at(11, 0), .hour)
        for metric in metrics {
            let minute = try #require(minutes[metric])
            #expect(minute.recordedThrough == Day.now)
            #expect(minute.buckets.count == 17)
            // 09:58 to 10:01 are recorded; 10:02 is the minute in progress, and nothing after it is.
            #expect(minute.buckets.prefix(4).allSatisfy { $0.summary != nil })
            #expect(minute.buckets.dropFirst(4).allSatisfy { $0.content == .unknown(.notReported) })
            // The quarter hour from 10:00 holds the two minutes that are recorded.
            let quarter = try #require(quarters[metric]).buckets
            #expect(quarter.map(\.start) == [Past.at(9, 45), Past.at(10, 0)])
            let partial = try #require(quarter.last?.summary)
            #expect(partial.coverage == 2.0 / 15)
            let held = try #require(minutes[metric]).buckets.filter { $0.start >= Past.at(10, 0) }.compactMap(\.average)
            #expect(held.count == 2)
            #expect(abs(partial.average - held.reduce(0, +) / 2) < 1e-12)
            // And the hour from 10:00 holds those two of its sixty.
            let hour = try #require(hours[metric]).buckets
            #expect(hour.map(\.start) == [Past.at(9, 0), Past.at(10, 0)])
            #expect(hour.first?.summary?.coverage == 1)
            #expect(hour.last?.summary?.coverage == 2.0 / 60)
        }
    }

    @Test func `it is recorded as far as the demo clock has reached, and no further than now`() async throws {
        let clock = DemoClock(start: Past.at(9, 30).addingTimeInterval(20))
        let provider = DemoHistoryProvider(scenario: Day.scenario, clock: clock)
        let metric = MetricID(CPUMetric.usage)
        let early = try #require(
            try await Past.read([metric], from: Past.at(9, 20), to: Past.at(9, 40), .minute, using: provider)[metric]
        )
        #expect(early.recordedThrough == Past.at(9, 30))
        #expect(early.buckets.prefix(10).allSatisfy { $0.summary != nil })
        #expect(early.buckets.dropFirst(10).allSatisfy { $0.content == .unknown(.notReported) })
        // What was recorded is what the later history says of the same minutes.
        let later = try #require(try await Past
            .read([metric], from: Past.at(9, 20), to: Past.at(9, 40), .minute)[metric])
        #expect(Array(early.buckets.prefix(10)) == Array(later.buckets.prefix(10)))
        // The clock moves on, and the provider follows; past "now" nothing more is recorded.
        clock.advance(to: Day.now.addingTimeInterval(3600))
        let after = try #require(try await Past.read(
            [metric],
            from: Past.at(9, 20),
            to: Past.at(10, 10),
            .minute,
            using: provider
        )[metric])
        #expect(after.recordedThrough == Day.now)
        #expect(after.buckets.filter { $0.summary != nil }.count == 42)
    }

    @Test func `before the demo has recorded anything it says so`() async throws {
        let clock = DemoClock(start: Day.now.addingTimeInterval(-40 * 86400))
        let provider = DemoHistoryProvider(scenario: Day.scenario, clock: clock)
        let metric = MetricID(CPUMetric.usage)
        let history = try #require(
            try await Past.read([metric], from: Past.at(9, 0), to: Past.at(10, 0), .minute, using: provider)[metric]
        )
        #expect(history.recordedThrough == nil)
        #expect(history.buckets.allSatisfy { $0.content == .unknown(.notReported) })
    }

    @Test func `a session serves the history of the same hour its vitals serve, on one clock`() async throws {
        let session = DemoSession(scenario: Day.scenario)
        let metric = MetricID(CPUMetric.usage)
        let before = try #require(
            try await Past
                .read([metric], from: Past.at(9, 3), to: Past.at(10, 0), .minute, using: session.history)[metric]
        )
        // The clock waits at midnight until the session starts: nothing of the morning is recorded yet.
        #expect(before.recordedThrough == Day.at(0, 0))
        #expect(before.buckets.allSatisfy { $0.content == .unknown(.notReported) })
        session.start()
        let started = try #require(
            try await Past
                .read([metric], from: Past.at(9, 3), to: Past.at(10, 0), .minute, using: session.history)[metric]
        )
        #expect(started.recordedThrough == Day.now)
        let expected = await Self.minutes(of: session.vitals.points(of: metric, since: .distantPast))
        #expect(started.buckets.allSatisfy { $0.content == expected[$0.start] })
    }

    // MARK: Where it meets the hour

    @Test func `no figure steps where the history meets the hour`() async throws {
        let metrics = await Past.everyMetricReadUnwatched()
        // The hour begins at 09:02: 09:01 is the last minute made up, 09:02 holds the hour's first 59 seconds, 09:03 is
        // the first whole minute of it.
        let histories = try await Past.read(metrics, from: Past.at(8, 50), to: Past.at(9, 15), .minute)
        let vitals = DemoVitals(now: Day.now)
        for metric in metrics {
            let buckets = try #require(histories[metric]).buckets
            if vitals.series(metric)?.series.counter != nil {
                // A counter keeps counting: no minute of it counts down across the seam.
                let lasts = buckets.compactMap(\.summary?.last)
                #expect(lasts.count == buckets.count)
                #expect(zip(lasts, lasts.dropFirst()).allSatisfy { $0 <= $1 }, "\(metric.name.text)")
                continue
            }
            let around = [Past.at(9, 1), Past.at(9, 2), Past.at(9, 3)].map { start in
                buckets.first { $0.start == start }?.average
            }
            guard around.contains(where: { $0 != nil }) else { continue }
            let values = try around.map { try #require($0, "\(metric.name.text)") }
            for (earlier, later) in zip(values, values.dropFirst()) {
                // Within 15% of the larger: the hour's own ramps and ripple, and no step.
                #expect(abs(earlier - later) <= 0.15 * max(abs(earlier), abs(later)), "\(metric.name.text): \(values)")
            }
        }
    }
}
