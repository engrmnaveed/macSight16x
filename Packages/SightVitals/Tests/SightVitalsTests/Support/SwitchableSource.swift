// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Available or not, and failing its reads or not, as the test says.
actor SwitchableSource: MetricSource {
    nonisolated let id: MetricSourceID
    private var isAvailable: Bool
    private var failsReads = false
    private var reads = 0

    init(_ id: MetricSourceID, isAvailable: Bool) {
        self.id = id
        self.isAvailable = isAvailable
    }

    func setAvailable(_ available: Bool) {
        isAvailable = available
    }

    func setFailsReads(_ fails: Bool) {
        failsReads = fails
    }

    func capabilities() -> SourceCapabilities {
        isAvailable ? StandIn.coverage() : .unavailable(.interfaceMissing)
    }

    func sample(context _: SampleContext) throws(SampleFailure) -> MetricReadings {
        guard isAvailable else { throw .unavailable(.interfaceMissing) }
        guard !failsReads else { throw .readFailed }
        reads += 1
        return [StandIn.metric: .known(Double(reads))]
    }
}
