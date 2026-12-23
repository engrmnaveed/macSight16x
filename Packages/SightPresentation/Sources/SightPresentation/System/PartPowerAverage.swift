// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// The power of the parts of the chip as System shows it: the mean of each part's last six known figures, half a
/// minute at the source's five seconds.
///
/// One figure can lie a quarter off under a steady load, since macOS adds the energy up in steps of about two seconds
/// (docs/engineering/vitals/component-power.md §4). The mean of six lies closer. It is worked out here, for the
/// screen; the sampler and the store keep each figure as it was read.
///
/// **No figure older than two of its own read intervals and two seconds is shown as current**, 12 seconds here
/// (docs/engineering/views.md §11.5). So a power that stops has its mean for as long, and then none; and a mean never
/// goes on over a longer stop.
///
/// **A mean goes on across an absence in which no read was missed.** After a longer one it begins anew: one from before
/// is not of now, and one over both would leave out the time between.
struct PartPowerAverage {
    /// How many figures a mean is made of at most.
    static let figures = 6

    /// How often the source is read, in seconds.
    let interval: TimeInterval

    /// Since when the source has been watched, or `nil` while it is not.
    let watchedSince: Date?

    let now: Date

    /// The three parts' means, each judged (`UndocumentedFigure`), from each part's metric as read, and how long they
    /// are over: as many intervals as the part with the fewest figures has, of those that have one, so the words never
    /// say more time than was read. With no figure at all it is one interval, and no row says it.
    func made(processor: VitalMetric, memory: VitalMetric, neuralEngine: VitalMetric) -> SystemPartPower {
        let processor = mean(of: processor)
        let memory = mean(of: memory)
        let neuralEngine = mean(of: neuralEngine)
        let count = [processor.count, memory.count, neuralEngine.count].filter { $0 > 0 }.min() ?? 1
        let judged = { UndocumentedFigure.judged($0, watchedSince: watchedSince, at: now) }
        return SystemPartPower(
            averagedOver: Double(count) * interval,
            atMost: Double(Self.figures) * interval,
            processor: judged(processor.metric),
            memory: judged(memory.metric),
            neuralEngine: judged(neuralEngine.metric)
        )
    }

    /// The mean of a metric's last known figures up to now without a stop (`withoutStop`), dated as the newest of them,
    /// and how many it is made of. A figure that is no longer waited for (`UndocumentedFigure.wait`) is too old for it.
    /// With none, what was read in this look, which says why there is no value.
    func mean(of metric: VitalMetric) -> (metric: VitalMetric, count: Int) {
        guard metric.availability == .available else { return (metric, 0) }
        let look = inThisLook(metric)
        let waitedFor = UndocumentedFigure.known(look, within: UndocumentedFigure.wait, at: now)
        let known = withoutStop(waitedFor).suffix(Self.figures)
        guard let newest = known.last else { return (look, 0) }
        let mean = known.map(\.value).reduce(0, +) / Double(known.count)
        // No interval: how old a figure may be is judged above, so the mean stands while one read gives nothing.
        let series = VitalSeries(readInterval: nil, points: [VitalPoint(time: newest.time, reading: .known(mean))])
        return (VitalMetric(unit: metric.unit, availability: .available, series: series), known.count)
    }

    /// The figures, oldest first, that lead up to now with no more than two intervals and the slack of every vital
    /// from each to the next, and from the newest to now. So one read that gives nothing does not end a mean, and after
    /// two the power has stopped: its figures are not of now, and no mean goes on over the time without any.
    private func withoutStop(_ figures: [(time: Date, value: Double)]) -> ArraySlice<(time: Date, value: Double)> {
        let longest = 2 * interval + VitalSeries.holdSlack
        var next = now
        var first = figures.endIndex
        while first > figures.startIndex, next.timeIntervalSince(figures[first - 1].time) <= longest {
            first -= 1
            next = figures[first].time
        }
        return figures[first...]
    }

    /// A metric with the readings of this look only, or with all of them when it goes on from the look before: as it
    /// began, the last figure was less than one interval old, so no read was missed. The look begins now while the
    /// source is not watched. One that begins after now, as when the Mac's clock is set back, does not say which
    /// readings are its own.
    private func inThisLook(_ metric: VitalMetric) -> VitalMetric {
        let start = watchedSince ?? now
        let last = metric.series.points.last { $0.time <= start && $0.reading.isKnown }
        if start > now || last.map({ start.timeIntervalSince($0.time) < interval }) ?? false {
            return metric
        }
        let series = VitalSeries(
            readInterval: metric.series.readInterval,
            points: metric.series.points.filter { $0.time >= start },
            gaps: metric.series.gaps
        )
        return VitalMetric(unit: metric.unit, availability: metric.availability, series: series)
    }
}
