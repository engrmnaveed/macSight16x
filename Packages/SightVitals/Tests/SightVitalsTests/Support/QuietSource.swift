// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// Returns the same readings every time and keeps no state: a source that does nothing. Each quiet source has its
/// own range of instances of one shared name, so no two sources share a metric.
struct QuietSource: MetricSource {
    static let value: MetricName = "quiet.value"
    static let identifiers: [MetricSourceID] = ["quiet0", "quiet1", "quiet2", "quiet3", "quiet4", "quiet5", "quiet6"]

    let id: MetricSourceID
    let firstMetric: MetricID
    private let readings: MetricReadings

    /// The quiet source at a position in `identifiers`, with this many metrics.
    init(_ position: Int, metrics: Int) {
        id = Self.identifiers[position]
        let instances = (0 ..< metrics).map { MetricID(Self.value, instance: .index(position * 1000 + $0)) }
        firstMetric = MetricID(Self.value, instance: .index(position * 1000))
        readings = Dictionary(uniqueKeysWithValues: instances.enumerated().map { index, metric in
            (metric, Observed<Double>.known(Double(index)))
        })
    }

    func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: [Self.value: .exact])
    }

    func sample(context _: SampleContext) -> MetricReadings {
        readings
    }
}
