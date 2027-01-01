// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// What the sampler holds of one metric for a chart: its points and its source's gaps from the last hour, how often
/// the source is read now, and the slowest its rule reads it.
///
/// The slowest interval has no default (ruling C7 of the M1-13 review): without it a source read once a minute while
/// nobody watched, and every second now, would show a break every other minute.
public struct HistoryTail: Sendable, Hashable {
    /// The points and gaps, oldest first, with the interval the source is read at now (`VitalSeries.readInterval`),
    /// which sets how long the newest reading is held to now.
    public let series: VitalSeries

    /// A previous sampler read seen alongside the first point before the sampler dropped it.
    /// It can establish continuity with the store, but is never drawn as a second value for its bucket.
    var preceding: VitalPoint?

    /// The slowest interval the source's rule reads it at, in seconds, at least one. Two reads less than twice this
    /// apart, with no gap between them or touching either, followed one another, so a minute between them with no
    /// reading had none due (store.md §5); reads further apart have a break between them.
    public let slowestInterval: TimeInterval

    /// Makes a tail. A slowest interval that is not a number of seconds of at least one is one second, the shortest
    /// a rule has, so a wrong one errs toward a break, never toward a line across a miss.
    public init(series: VitalSeries, slowestInterval: TimeInterval) {
        self.series = series
        self.slowestInterval = slowestInterval.isFinite ? max(slowestInterval, 1) : 1
    }

    /// Makes a tail whose slowest interval is its source's rule's: the interval while nobody watches, or while
    /// watched for a source not read otherwise.
    public init(series: VitalSeries, rule: SamplingRule) {
        self.init(series: series, slowestInterval: (rule.otherwise ?? rule.whileWatched) / .seconds(1))
    }

    /// A tail with nothing in it.
    public static let empty = HistoryTail(series: .empty, slowestInterval: 1)

    /// A bucket's midpoint and the store's watermark cannot date its last read. Only a pair seen
    /// together in memory can show that the last known bucket and the first raw point follow one another.
    func joins(_ last: HistoryStep, in history: RecordedHistory, at start: Date, unit: VitalUnit) -> Bool {
        guard let previous = preceding, let first = series.points.first, first.time == start,
              last.span.start <= previous.time, previous.time < last.span.end,
              let through = history.recordedThrough, through > previous.time,
              HistoryStep.reading(previous, unit: unit).kind == .known,
              HistoryStep.reading(first, unit: unit).kind == .known,
              start.timeIntervalSince(previous.time) < 2 * quietInterval
        else { return false }
        return !history.gaps.contains { $0.from <= start && $0.to >= previous.time }
            && !series.gaps.contains { $0.from <= start && $0.to >= previous.time }
    }

    /// Where the tail's record begins: its first point or gap at or before now. Before it the sampler holds nothing,
    /// because its hour does not reach back so far or it was not running.
    func coverageStart(at now: Date) -> Date? {
        let point = series.points.first { $0.time <= now }?.time
        let gap = series.gaps.first { $0.from <= now }?.from
        switch (point, gap) {
        case let (point?, gap?): return min(point, gap)
        case let (point, gap): return point ?? gap
        }
    }

    /// Whether the tail holds a reading in a stretch, at or before now, that is a value that can be right in a unit.
    func hasKnownReading(in span: DateInterval, unit: VitalUnit, at now: Date) -> Bool {
        series.points.contains { point in
            guard point.time >= span.start, point.time < span.end, point.time <= now,
                  case let .known(value) = point.reading
            else { return false }
            return unit.value(of: value) != nil
        }
    }

    /// The stretch from the newest reading to now, when the source has not been read for twice its slowest interval or
    /// more and no gap has started since (ruling E4): the rule two readings are judged by (C2), applied to the stretch
    /// that ends at now. Nothing was read there, and nothing says why.
    func silence(at now: Date) -> DateInterval? {
        guard let last = series.current(at: now), now.timeIntervalSince(last.time) >= 2 * quietInterval,
              !series.gaps.contains(where: { $0.from > last.time && $0.from <= now })
        else { return nil }
        return DateInterval(start: last.time, end: now)
    }

    /// Whether the tail's record reaches back to a time: it begins no later than `startTolerance` after it.
    func reaches(_ start: Date, at now: Date) -> Bool {
        coverageStart(at: now).map { $0 <= start.addingTimeInterval(startTolerance) } ?? false
    }

    /// How long after a window's start the tail's first reading may come and still count as reaching the start: one
    /// read at the slowest interval, plus the slack a read takes to arrive.
    var startTolerance: TimeInterval {
        slowestInterval + VitalSeries.holdSlack
    }

    /// The interval that judges whether two reads followed one another (store.md §5).
    var quietInterval: TimeInterval {
        slowestInterval
    }
}
