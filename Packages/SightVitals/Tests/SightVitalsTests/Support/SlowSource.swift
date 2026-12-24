// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Takes a set time on the test's clock to answer each read, or to fail it. A cancelled read answers at once.
actor SlowSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let clock: ManualClock
    private let takes: Duration
    private let rule: SamplingRule
    private let failsReads: Bool
    private(set) var reads = 0

    init(
        _ id: MetricSourceID,
        clock: ManualClock,
        takes: Duration,
        rule: SamplingRule = .standard,
        failsReads: Bool = false
    ) {
        self.id = id
        self.clock = clock
        self.takes = takes
        self.rule = rule
        self.failsReads = failsReads
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage(rule)
    }

    func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        reads += 1
        let read = reads
        try? await clock.sleep(until: clock.now.advanced(by: takes), tolerance: nil)
        guard !failsReads else { throw .readFailed }
        return [StandIn.metric: .known(Double(read))]
    }
}
