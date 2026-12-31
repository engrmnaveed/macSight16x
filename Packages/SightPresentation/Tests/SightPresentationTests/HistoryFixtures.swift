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
            gaps: gaps.compactMap(RecordedGap.init),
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
        slowest: TimeInterval = 5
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

    // MARK: The review's reproductions

    /// US English in UTC, as the views' tests use.
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: TimeZone(identifier: "UTC") ?? .gmt
    )

    /// A chart's series of a share, at `now` seconds from `base`.
    static func history(
        _ range: ChartRange,
        now: TimeInterval,
        stored: StoredHistory,
        tail: HistoryTail
    ) -> HistorySeries {
        HistorySeries(range: range, now: at(now), unit: .fraction, stored: stored, tail: tail)
    }

    /// What the store gives for a range's request: every bucket of the request, known (`value`) in the buckets that
    /// end by `knownUntil`, unknown after; recorded through `through`.
    static func storeOver(
        _ range: ChartRange,
        now: TimeInterval,
        tails: [HistoryTail],
        knownUntil: TimeInterval,
        through: TimeInterval?,
        value: Double = 0.3
    ) -> StoredHistory {
        guard let request = HistorySeries.request(for: range, now: at(now), tails: tails) else { return .notRead }
        let resolution = request.resolution
        let buckets = resolution.bucketStarts(covering: request.range).map { start in
            let end = start.addingTimeInterval(resolution.interval)
            return HistoryBucket(start: start, content: seconds(end) <= knownUntil ? summary(value) : unknown)
        }
        return .recorded(RecordedHistory(
            metric: metric,
            resolution: resolution,
            buckets: buckets,
            gaps: [],
            recordedThrough: through.map(at)
        ))
    }

    /// What VoiceOver reads of a series' breaks, and its caption, at `now` seconds from `base`.
    static func words(_ history: HistorySeries, now: TimeInterval) -> (spoken: String?, caption: String?) {
        (
            history.note.spokenBreaks(now: at(now), formatter: formatter),
            history.note.caption(now: at(now), formatter: formatter)
        )
    }

    /// The readings of a tail, at or before now, that are values that can be right in a share.
    static func validReadings(_ tail: HistoryTail, now: TimeInterval) -> [VitalPoint] {
        tail.series.points.filter { point in
            guard case let .known(value) = point.reading else { return false }
            return point.time <= at(now) && VitalUnit.fraction.value(of: value) != nil
        }
    }
}
