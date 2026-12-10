// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals

/// Times, buckets and tails for the history tests. Every time is given in seconds from `base`, 10:00 on 2 December
/// 2026 UTC, a whole hour; "now" is 10:02:20 unless a test says otherwise.
enum History {
    static let base = Date(timeIntervalSince1970: 1_796_205_600)
    static let now = at(140)
    static let metric = MetricID(CPUMetric.usage)

    /// The time `seconds` after `base` (negative: before it).
    static func at(_ seconds: TimeInterval) -> Date {
        base.addingTimeInterval(seconds)
    }

    /// Seconds from `base` to a time.
    static func seconds(_ date: Date) -> TimeInterval {
        date.timeIntervalSince(base)
    }

    // MARK: The store's buckets

    /// A bucket with known readings that average `value`.
    static func summary(_ value: Double) -> HistoryBucket.Content {
        .summary(BucketSummary(average: value, minimum: value, maximum: value, last: value, coverage: 1))
    }

    static let unknown = HistoryBucket.Content.unknown(.notReported)

    /// Buckets one after another from a start in seconds, one per content.
    static func buckets(
        from start: TimeInterval,
        _ resolution: HistoryResolution,
        _ contents: [HistoryBucket.Content]
    ) -> [HistoryBucket] {
        contents.enumerated().map { HistoryBucket(
            start: at(start + Double($0.offset) * resolution.interval),
            content: $0.element
        ) }
    }

    /// What the store gave: buckets, its gaps, and how far it has recorded, in seconds from `base`.
    static func stored(
        _ resolution: HistoryResolution,
        _ buckets: [HistoryBucket],
        gaps: [ObservationGap] = [],
        through: TimeInterval? = 120
    ) -> StoredHistory {
        .recorded(RecordedHistory(
            metric: metric,
            resolution: resolution,
            buckets: buckets,
            gaps: gaps,
            recordedThrough: through.map(at)
        ))
    }

    // MARK: The sampler's tail

    /// A known reading at `seconds`.
    static func point(_ seconds: TimeInterval, _ value: Double) -> VitalPoint {
        VitalPoint(time: at(seconds), reading: .known(value))
    }

    /// An unknown reading at `seconds`.
    static func unknownPoint(_ seconds: TimeInterval) -> VitalPoint {
        VitalPoint(time: at(seconds), reading: .unknown(.notReported))
    }

    /// Readings of one value every `every` seconds over a stretch, both ends included.
    static func readings(
        from start: TimeInterval,
        to end: TimeInterval,
        every: TimeInterval = 1,
        _ value: Double
    ) -> [VitalPoint] {
        stride(from: start, through: end, by: every).map { point($0, value) }
    }

    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason = .sourceFailed) -> ObservationGap {
        ObservationGap(from: at(from), to: at(to), reason: reason)!
    }

    static func tail(
        _ points: [VitalPoint],
        gaps: [ObservationGap] = [],
        interval: TimeInterval? = 1,
        slowest: TimeInterval? = nil
    ) -> HistoryTail {
        HistoryTail(series: VitalSeries(readInterval: interval, points: points, gaps: gaps), slowestInterval: slowest)
    }

    // MARK: Reading the result

    /// A point as the tests write it: seconds from `base`, and the value or `nil` for an unknown reading.
    struct Point: Equatable, CustomStringConvertible {
        let seconds: TimeInterval
        let value: Double?

        init(_ seconds: TimeInterval, _ value: Double?) {
            self.seconds = seconds
            self.value = value
        }

        init(_ point: VitalPoint) {
            seconds = History.seconds(point.time)
            if case let .known(value) = point.reading {
                self.value = value
            } else {
                value = nil
            }
        }

        var description: String {
            "\(seconds): \(value.map { "\($0)" } ?? "unknown")"
        }
    }

    static func points(_ history: HistorySeries) -> [Point] {
        history.series.points.map(Point.init)
    }

    /// The lines a chart draws, as runs of seconds from `base`.
    static func lines(_ history: HistorySeries, _ range: ChartRange, now: Date = now) -> [[TimeInterval]] {
        let metric = VitalMetric(unit: .fraction, availability: .available, series: history.series)
        return metric.lines(in: range.window(endingAt: now)).map { $0.map { seconds($0.time) } }
    }

    /// The note's breaks, in seconds from `base`.
    static func breaks(_ history: HistorySeries) -> [[TimeInterval]] {
        history.note.breaks.map { [seconds($0.start), seconds($0.end)] }
    }
}
