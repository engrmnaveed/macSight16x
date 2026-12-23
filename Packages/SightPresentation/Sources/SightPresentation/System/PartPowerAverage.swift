// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// The power of the parts of the chip as System shows it: the mean of each part's last six known figures, half a
/// minute at the source's five seconds.
///
/// One figure can lie a quarter off under a steady load, since macOS adds the energy up in steps of about two seconds
/// (docs/engineering/vitals/component-power.md §4). The mean of six lies closer. It is worked out here, for the
/// screen; the sampler and the store keep each figure as it was read.
enum PartPowerAverage {
    /// How many figures a mean is made of at most.
    static let figures = 6

    /// The three parts' means, from each part's metric as read every `interval` seconds, and how long they are over:
    /// as many intervals as the part with the fewest figures has, of those that have one, so the words never say more
    /// time than was read. With no figure at all it is one interval, and no row says it.
    static func made(
        processor: VitalMetric,
        memory: VitalMetric,
        neuralEngine: VitalMetric,
        interval: TimeInterval,
        at now: Date
    ) -> SystemPartPower {
        let processor = mean(of: processor, interval: interval, at: now)
        let memory = mean(of: memory, interval: interval, at: now)
        let neuralEngine = mean(of: neuralEngine, interval: interval, at: now)
        let count = [processor.count, memory.count, neuralEngine.count].filter { $0 > 0 }.min() ?? 1
        return SystemPartPower(
            averagedOver: Double(count) * interval,
            atMost: Double(figures) * interval,
            processor: processor.metric,
            memory: memory.metric,
            neuralEngine: neuralEngine.metric
        )
    }

    /// The mean of a metric's last known figures, dated as the newest of them, and how many it is made of. A figure
    /// older than six intervals and a second is too old for it. With none the metric stays as it was read, so it says
    /// why there is no value.
    static func mean(
        of metric: VitalMetric,
        interval: TimeInterval,
        at now: Date
    ) -> (metric: VitalMetric, count: Int) {
        guard metric.availability == .available else { return (metric, 0) }
        let age = Double(figures) * interval + 1
        let known = UndocumentedFigure.known(metric, within: age, at: now).suffix(figures)
        guard let newest = known.last else { return (metric, 0) }
        let mean = known.map(\.value).reduce(0, +) / Double(known.count)
        // No interval: how old a figure may be is judged above, so the mean stands while one read gives nothing.
        let series = VitalSeries(readInterval: nil, points: [VitalPoint(time: newest.time, reading: .known(mean))])
        return (VitalMetric(unit: metric.unit, availability: .available, series: series), known.count)
    }
}
