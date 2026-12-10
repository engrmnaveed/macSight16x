// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI
import SightVitals

/// What the sampler holds of one metric for a chart: its points and its source's gaps from the last hour, how often
/// the source is read now, and the slowest its rule reads it.
public struct HistoryTail: Sendable, Hashable {
    /// The points and gaps, oldest first, with the interval the source is read at now (`VitalSeries.readInterval`),
    /// which sets how long the newest reading is held to now.
    public let series: VitalSeries

    /// The slowest interval the source's rule reads it at, in seconds, or `nil` to take the series' interval. Two
    /// reads less than twice this apart, with no gap between them, followed one another, so a minute between them
    /// with no reading had none due (store.md §5).
    public let slowestInterval: TimeInterval?

    /// Makes a tail. A slowest interval that is not positive and finite is none.
    public init(series: VitalSeries, slowestInterval: TimeInterval? = nil) {
        self.series = series
        self.slowestInterval = slowestInterval.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    /// Makes a tail whose slowest interval is its source's rule's: the interval while nobody watches, or while
    /// watched for a source not read otherwise.
    public init(series: VitalSeries, rule: SamplingRule) {
        self.init(series: series, slowestInterval: (rule.otherwise ?? rule.whileWatched) / .seconds(1))
    }

    /// A tail with nothing in it.
    public static let empty = HistoryTail(series: .empty)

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

    /// Whether the tail's record reaches back to a time: it begins no later than `startTolerance` after it.
    func reaches(_ start: Date, at now: Date) -> Bool {
        coverageStart(at: now).map { $0 <= start.addingTimeInterval(startTolerance) } ?? false
    }

    /// How long after a window's start the tail's first reading may come and still count as reaching the start: one
    /// read at the slowest interval, plus the slack a read takes to arrive.
    var startTolerance: TimeInterval {
        (slowestInterval ?? series.readInterval ?? 0) + VitalSeries.holdSlack
    }

    /// The interval that judges whether two reads followed one another, at least a second (store.md §5).
    var quietInterval: TimeInterval {
        max(slowestInterval ?? series.readInterval ?? 1, 1)
    }
}
