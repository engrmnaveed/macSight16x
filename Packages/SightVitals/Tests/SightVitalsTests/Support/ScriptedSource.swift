// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Fails or succeeds as its script says, one entry per read, then succeeds.
actor ScriptedSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let rule: SamplingRule
    private var script: [SampleFailure?]
    private(set) var reads = 0

    init(_ id: MetricSourceID, rule: SamplingRule = .standard, script: [SampleFailure?]) {
        self.id = id
        self.rule = rule
        self.script = script
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage(rule)
    }

    func sample(context _: SampleContext) throws(SampleFailure) -> MetricReadings {
        reads += 1
        if !script.isEmpty, let failure = script.removeFirst() {
            throw failure
        }
        return [StandIn.metric: .known(Double(reads))]
    }
}
