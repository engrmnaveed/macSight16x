// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// Turns what the sampler holds into the minutes and gaps one pull writes. Pure, so it can be tested with exact times.
///
/// A point carries the wall-clock time its read began. Each closed minute in the window becomes one row per metric.
/// A minute with no point becomes a quiet row ("no read was due") only when it lies between two points of its metric
/// that are less than twice the source's slowest interval apart, with no gap of the source between them; otherwise it
/// gets no row and reads back as unknown (docs/engineering/store.md §5).
enum IntakeCollector {
    /// How much longer than the slowest interval two points may be apart and still count as one read after another.
    /// A late wakeup reads the slot it missed, so a read can come up to one interval late without a gap.
    static let quietFactor: Double = 2

    /// How long a metric's newest point is remembered: twice the longest interval a rule may have, so a quiet minute
    /// can still be judged, and no longer, so metrics that come and go do not pile up.
    static let memoryReach: TimeInterval = 2 * 3600

    /// The minutes and gaps of a pull, updating what the intake remembers.
    static func collect(
        _ fetches: [SourceFetch],
        window: IntakeWindow,
        memory: inout IntakeMemory,
        now: Date
    ) -> PullBatch {
        var batch = PullBatch()
        for fetch in fetches.sorted(by: { $0.source.text < $1.source.text }) {
            let times = fetch.points.values.flatMap { $0.map(\.time) }.sorted()
            let gaps = fetch.gaps.map { ProviderSeam.covering($0, nextPoints: times) }
            batch.gaps += gaps.map { SourceGap(source: fetch.source, gap: $0) }
            for (metric, points) in fetch.points.sorted(by: { order($0.key, $1.key) }) {
                let read = minutes(
                    of: metric,
                    in: fetch,
                    points: points,
                    window: window,
                    before: memory.written[metric]
                )
                batch.minutes += read.rows
                memory.written[metric] = read.written.filter { $0.key >= window.end - 60 }
                let quiet = quietMinutes(
                    of: metric,
                    in: fetch,
                    points: points,
                    gaps: gaps,
                    after: memory.lastPoint[metric]
                )
                batch.quiet += quiet.rows.filter { $0.row.start < window.end }
                memory.lastPoint[metric] = quiet.last
            }
            var seen = memory.seen[fetch.source, default: [:]]
            for (metric, points) in fetch.points {
                if let last = points.last?.time {
                    seen[metric] = max(seen[metric] ?? last, last)
                }
            }
            memory.seen[fetch.source] = seen.filter { now.timeIntervalSince($0.value) < 3600 }
        }
        memory.lastPoint = memory.lastPoint.filter { now.timeIntervalSince($0.value) < memoryReach }
        memory.written = memory.written.filter { memory.lastPoint[$0.key] != nil }
        return batch
    }

    /// A metric's closed minutes in the window, and how many readings each had. A minute before the look-back's end
    /// is left out unless it gained readings since the previous pull wrote it.
    private static func minutes(
        of metric: MetricID,
        in fetch: SourceFetch,
        points: [MetricPoint],
        window: IntakeWindow,
        before: [Int64: Int]?
    ) -> (rows: [SeriesMinute], written: [Int64: Int]) {
        let byMinute = Dictionary(grouping: points.filter {
            let minute = minuteStart($0.time)
            return minute >= window.start && minute < window.end
        }) { minuteStart($0.time) }
        var rows: [SeriesMinute] = []
        var written: [Int64: Int] = [:]
        for minute in byMinute.keys.sorted() {
            let row = MinuteRow(start: minute, points: byMinute[minute, default: []])
            if minute < window.lookBackEnd, row.count <= before?[minute] ?? 0 {
                continue
            }
            rows.append(SeriesMinute(metric: metric, source: fetch.source, row: row))
            written[minute] = row.count
        }
        return (rows, written)
    }

    /// The minutes with no point that lie between two points read one after the other, and the newest point's time.
    private static func quietMinutes(
        of metric: MetricID,
        in fetch: SourceFetch,
        points: [MetricPoint],
        gaps: [ObservationGap],
        after previous: Date?
    ) -> (rows: [SeriesMinute], last: Date?) {
        var rows: [SeriesMinute] = []
        var previous = previous
        for point in points {
            guard let last = previous else {
                previous = point.time
                continue
            }
            guard point.time > last else { continue }
            if isContinuous(from: last, to: point.time, slowest: fetch.slowestInterval, gaps: gaps) {
                for minute in stride(from: minuteStart(last) + 60, to: minuteStart(point.time), by: 60) {
                    rows.append(SeriesMinute(metric: metric, source: fetch.source, row: .quiet(at: minute)))
                }
            }
            previous = point.time
        }
        return (rows, previous)
    }

    /// Whether one read followed another with nothing missed between them.
    static func isContinuous(
        from earlier: Date,
        to later: Date,
        slowest: TimeInterval,
        gaps: [ObservationGap]
    ) -> Bool {
        later.timeIntervalSince(earlier) < quietFactor * max(slowest, 1)
            && !gaps.contains { $0.from <= later && $0.to >= earlier }
    }

    /// A fixed order of metrics, so a pull writes in the same order each time.
    static func order(_ lhs: MetricID, _ rhs: MetricID) -> Bool {
        let (left, right) = (SeriesKey(lhs), SeriesKey(rhs))
        return (left.name, left.kind, left.index, left.text, left.truncated ? 1 : 0)
            < (right.name, right.kind, right.index, right.text, right.truncated ? 1 : 0)
    }
}
