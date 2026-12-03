// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Reports itself unavailable, and counts the reads it should never get.
actor UnavailableSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let reason: SourceUnavailableReason
    private(set) var reads = 0

    init(_ id: MetricSourceID, reason: SourceUnavailableReason) {
        self.id = id
        self.reason = reason
    }

    func capabilities() -> SourceCapabilities {
        .unavailable(reason)
    }

    func sample(context _: SampleContext) throws(SampleFailure) -> MetricReadings {
        reads += 1
        throw .unavailable(reason)
    }
}
