// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One line of a System panel's chart: the metric as the sampler reads it now, the series the chart draws over the
/// range, and what the chart says about the history it cannot draw.
///
/// The two series are apart on purpose (M1-13's review of chart history): the value shown, its state and a legend
/// key come from the sampler's own readings (`now`), because a longer range's series carries bucket means and has no
/// read interval unless its newest point is the sampler's. The chart draws `history`. Pull request C builds `history`
/// and `note` with `HistorySeries`, one tail made with `HistoryTail(series:rule:)` per metric, and passes each
/// metric's own unit.
public struct SystemMetricLine: Sendable, Codable, Hashable {
    /// The metric as the sampler reads it: its unit, whether its source can read, and its recent readings.
    public let now: VitalMetric

    /// What the chart draws over the range: points and gaps, with the source's read interval when the newest point is
    /// the sampler's own.
    public let history: VitalSeries

    /// What the chart says about history it cannot draw: where the record begins, missing history, breaks.
    public let note: ChartNote

    /// Makes a line from the sampler's metric, the range's series and the note.
    public init(now: VitalMetric, history: VitalSeries, note: ChartNote = .none) {
        self.now = now
        self.history = history
        self.note = note
    }

    /// A line whose chart is the sampler's own series: the last hour, when the sampler holds it.
    public init(_ metric: VitalMetric, note: ChartNote = .none) {
        self.init(now: metric, history: metric.series, note: note)
    }

    /// A line whose source has not answered yet, in a unit: it has no value and no line.
    public static func notAnswered(_ unit: VitalUnit) -> Self {
        Self(VitalMetric(unit: unit, availability: .notAnsweredYet, series: .empty))
    }

    /// The metric the chart draws: the source's unit and availability over the range's series.
    var drawn: VitalMetric {
        VitalMetric(unit: now.unit, availability: now.availability, series: history)
    }
}
