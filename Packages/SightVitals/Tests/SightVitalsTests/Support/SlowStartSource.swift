// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Answers its first request for capabilities late, and wrongly: unavailable, after two seconds on the test's
/// clock. Every later request is answered at once: available.
actor SlowStartSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let clock: ManualClock
    private var requests = 0

    init(_ id: MetricSourceID, clock: ManualClock) {
        self.id = id
        self.clock = clock
    }

    func capabilities() async -> SourceCapabilities {
        requests += 1
        guard requests == 1 else { return StandIn.coverage() }
        try? await clock.sleep(until: clock.now.advanced(by: .seconds(2)), tolerance: nil)
        return .unavailable(.interfaceMissing)
    }

    func sample(context _: SampleContext) -> MetricReadings {
        [StandIn.metric: .known(1)]
    }
}
