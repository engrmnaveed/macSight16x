// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Takes a set time on the test's clock to answer each read. A cancelled read answers at once.
actor SlowSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let clock: ManualClock
    private let takes: Duration
    private(set) var reads = 0

    init(_ id: MetricSourceID, clock: ManualClock, takes: Duration) {
        self.id = id
        self.clock = clock
        self.takes = takes
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage()
    }

    func sample(context _: SampleContext) async -> MetricReadings {
        reads += 1
        let read = reads
        try? await clock.sleep(until: clock.now.advanced(by: takes), tolerance: nil)
        return [StandIn.metric: .known(Double(read))]
    }
}
