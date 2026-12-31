// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// Reads one source's metrics from a provider as views receive them: points since a date, the source's gaps,
/// availability from its capabilities, and the interval each reading is judged by (`VitalsMapping.readInterval`).
/// The meter and Glance read through it.
struct SourceReader {
    let provider: any VitalsProvider
    let id: MetricSourceID
    let capabilities: SourceCapabilities?

    /// Whether the source is watched now.
    let isWatched: Bool

    /// Since when it has been watched, or `nil`: a reading taken before then is judged at the slower interval.
    let watchedSince: Date?

    /// The oldest point and gap read.
    let since: Date

    /// The slower of a source's two intervals, in seconds.
    static func slowest(_ capabilities: SourceCapabilities) -> TimeInterval {
        (capabilities.rule.otherwise ?? capabilities.rule.whileWatched) / .seconds(1)
    }

    func gaps() async -> [ObservationGap] {
        await provider.gaps(of: id, since: since)
    }

    /// A metric's points since `since`.
    func points(_ metric: MetricID) async -> [MetricPoint] {
        await provider.points(of: metric, since: since)
    }

    /// A metric with its points since `since`, the source's gaps, availability and interval. The unit of a state such
    /// as pressure is only a carrier: its series is mapped to words, never shown as a number.
    func metric(_ name: MetricName, _ unit: VitalUnit, gaps: [ObservationGap]) async -> VitalMetric {
        await metric(MetricID(name), unit, gaps: gaps)
    }

    /// A metric of one instance, such as a volume, as `metric(_:_:gaps:)` reads one without.
    func metric(_ metric: MetricID, _ unit: VitalUnit, gaps: [ObservationGap]) async -> VitalMetric {
        let points = await points(metric)
        return self.metric(metric.name, unit, points: points, gaps: gaps)
    }

    /// A metric from points already read, or worked out from other metrics' points.
    func metric(_ name: MetricName, _ unit: VitalUnit, points: [MetricPoint], gaps: [ObservationGap]) -> VitalMetric {
        let interval = capabilities.map {
            VitalsMapping.readInterval(
                rule: $0.rule,
                isWatched: isWatched,
                newestReadAt: points.last?.time,
                watchedSince: watchedSince
            )
        }
        return VitalMetric(
            unit: unit,
            availability: VitalsMapping.availability(of: name, in: capabilities),
            series: VitalSeries(
                readInterval: interval,
                slowestInterval: capabilities.map(Self.slowest),
                points: points.map(VitalsMapping.point),
                gaps: gaps
            )
        )
    }
}
