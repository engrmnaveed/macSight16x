// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Answers at once with the number of times it has been read.
actor CountingSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let rule: SamplingRule
    private(set) var reads = 0

    init(_ id: MetricSourceID, rule: SamplingRule = .standard) {
        self.id = id
        self.rule = rule
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage(rule)
    }

    func sample(context _: SampleContext) -> MetricReadings {
        reads += 1
        return [StandIn.metric: .known(Double(reads))]
    }
}
