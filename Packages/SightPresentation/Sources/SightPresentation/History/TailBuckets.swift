// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The sampler's tail put into buckets as the metrics store puts its readings (store.md §4, §5), so the stretch the
/// store has not recorded yet reads at a longer range as the rest of the chart does.
///
/// Each minute is summed up first: the mean of its readings that are values that can be right in the unit; unknown
/// when it was read and nothing known came (a reading that gave nothing, or one that cannot be right, never averaged
/// in: ruling C6), or a gap of the source overlaps it; no read due when it lies between two reads less than twice the
/// slowest interval apart with no gap between them or touching either; unknown otherwise. A minute after the newest
/// reading is not due yet and counts for nothing. A longer bucket is the mean of its known minutes' means; with none,
/// it is unknown when any minute is, no read due when any minute had none due, and nothing otherwise.
///
/// A whole bucket is drawn at its midpoint, as the store's are. The newest bucket with a known reading is drawn at its
/// newest known reading instead, so no point is dated after now; when that reading is held to now, it follows the
/// bucket as a point of its own (`HistorySeries.bucketSteps`, ruling E2). A bucket's record begins at its first known
/// reading, so a break before it ends there, and the bucket is then drawn no earlier (`HistoryStep.place`, ruling E3).
enum TailBuckets {
    /// What one minute, or one longer bucket, of the tail holds.
    private enum Content {
        case known(mean: Double, first: Date, newest: Date)
        case unknown
        case quiet
        case notDue

        var isKnown: Bool {
            if case .known = self {
                return true
            }
            return false
        }
    }

    /// A minute or a longer bucket: when it starts, and what it holds.
    private struct Bucket {
        let span: DateInterval
        let content: Content
    }

    /// The tail's buckets from a bucket boundary to now, in a unit, as steps.
    static func steps(
        of tail: HistoryTail,
        unit: VitalUnit,
        from start: Date,
        resolution: HistoryResolution,
        now: Date
    ) -> [HistoryStep] {
        let minutes = minutes(of: tail, unit: unit, from: start, now: now)
        var buckets: [Bucket] = []
        var index = 0
        while index < minutes.count {
            let bucketStart = resolution.bucketStart(containing: minutes[index].span.start)
            var group: [Content] = []
            while index < minutes.count, resolution.bucketStart(containing: minutes[index].span.start) == bucketStart {
                group.append(minutes[index].content)
                index += 1
            }
            let span = DateInterval(start: bucketStart, duration: resolution.interval)
            buckets.append(Bucket(span: span, content: combined(group)))
        }
        let newestKnown = buckets.lastIndex { $0.content.isKnown }
        return buckets.indices.compactMap { index in
            step(buckets[index], atNewest: index == newestKnown, now: now)
        }
    }

    /// A bucket's content from its minutes'.
    private static func combined(_ minutes: [Content]) -> Content {
        var means: [Double] = []
        var first: Date?
        var newest: Date?
        var unknown = false
        var quiet = false
        for minute in minutes {
            switch minute {
            case let .known(mean, earliest, latest):
                means.append(mean)
                first = min(first ?? earliest, earliest)
                newest = max(newest ?? latest, latest)
            case .unknown: unknown = true
            case .quiet: quiet = true
            case .notDue: continue
            }
        }
        if let first, let newest, !means.isEmpty {
            return .known(mean: means.reduce(0, +) / Double(means.count), first: first, newest: newest)
        }
        return unknown ? .unknown : quiet ? .quiet : .notDue
    }

    /// A bucket's step, or `nil` when nothing in it counts yet.
    private static func step(_ bucket: Bucket, atNewest: Bool, now: Date) -> HistoryStep? {
        let span = bucket.span
        let midpoint = min(span.start.addingTimeInterval(span.duration / 2), now)
        switch bucket.content {
        case let .known(mean, first, newest):
            return .known(mean, at: atNewest ? newest : midpoint, span: span, recordStart: first)
        case .unknown: return .unknown(.notReported, at: midpoint, span: span)
        case .quiet: return .quiet(span)
        case .notDue: return nil
        }
    }

    /// The tail's minutes from a minute boundary to the one that holds now.
    private static func minutes(of tail: HistoryTail, unit: VitalUnit, from start: Date, now: Date) -> [Bucket] {
        let points = tail.series.points.filter { $0.time <= now }
        let gaps = tail.series.gaps.filter { $0.from <= now }
        let lastMinute = HistoryResolution.minute.bucketStart(containing: now)
        var next = points.firstIndex { $0.time >= start } ?? points.endIndex
        var previous = next > points.startIndex ? points[next - 1].time : nil
        var minutes: [Bucket] = []
        var minuteStart = start
        while minuteStart <= lastMinute {
            let span = DateInterval(start: minuteStart, duration: 60)
            var sum = 0.0
            var known: [Date] = []
            let first = next
            while next < points.endIndex, points[next].time < span.end {
                if case let .known(reading) = points[next].reading, let value = unit.value(of: reading) {
                    sum += value
                    known.append(points[next].time)
                }
                previous = points[next].time
                next += 1
            }
            let content: Content = if let earliest = known.first, let latest = known.last {
                .known(mean: sum / Double(known.count), first: earliest, newest: latest)
            } else if next > first || gaps.contains(where: { $0.from < span.end && $0.to > span.start }) {
                .unknown
            } else {
                emptyMinute(after: previous, before: next < points.endIndex ? points[next].time : nil, tail, gaps)
            }
            minutes.append(Bucket(span: span, content: content))
            minuteStart = span.end
        }
        return minutes
    }

    /// A minute with no reading and no gap: not due yet after the newest reading; no read due between two reads that
    /// followed one another (store.md §5); unknown otherwise.
    private static func emptyMinute(
        after previous: Date?,
        before next: Date?,
        _ tail: HistoryTail,
        _ gaps: [ObservationGap]
    ) -> Content {
        guard let next else { return .notDue }
        guard let previous,
              next.timeIntervalSince(previous) < 2 * tail.quietInterval,
              !gaps.contains(where: { $0.from <= next && $0.to >= previous })
        else { return .unknown }
        return .quiet
    }
}
