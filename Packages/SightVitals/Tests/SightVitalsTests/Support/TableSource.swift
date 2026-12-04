// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Reports the capabilities and returns the readings the test sets, counts the requests for its capabilities, and
/// keeps every `SourceRequests` it is handed. Its answers can take time on the test's clock.
actor TableSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let clock: ManualClock?
    private var table: SourceCapabilities
    private var readings: MetricReadings
    /// How long each request for capabilities takes on the test's clock, from the given request on.
    private var slowAsks: (from: Int, takes: Duration)?
    private var failsReads = false
    /// How long each read takes on the test's clock.
    private var slowReads: Duration?

    /// How many times the source has been asked what it can tell.
    private(set) var asks = 0
    private(set) var reads = 0
    /// Every value handed over by `connect(_:)`, oldest first.
    private(set) var received: [SourceRequests] = []
    /// For each run that asked this source: whether `connect(_:)` came before the run's first request.
    private(set) var connectedBeforeAsked: [Bool] = []
    private var asksAtLastConnect = 0

    init(
        _ id: MetricSourceID,
        table: SourceCapabilities = StandIn.coverage(),
        readings: MetricReadings = [StandIn.metric: .known(1)],
        clock: ManualClock? = nil
    ) {
        self.id = id
        self.table = table
        self.readings = readings
        self.clock = clock
    }

    func set(table: SourceCapabilities) {
        self.table = table
    }

    func set(readings: MetricReadings) {
        self.readings = readings
    }

    func setFailsReads(_ fails: Bool) {
        failsReads = fails
    }

    /// Makes every request for capabilities from the `first`-th on take `duration` on the test's clock. A cancelled
    /// request answers at once.
    func setAsks(from first: Int, take duration: Duration) {
        slowAsks = (first, duration)
    }

    /// Makes every read take `duration` on the test's clock. A cancelled read answers at once.
    func setReads(take duration: Duration) {
        slowReads = duration
    }

    func connect(_ requests: SourceRequests) async {
        received.append(requests)
        connectedBeforeAsked.append(false)
        asksAtLastConnect = asks
    }

    func capabilities() async -> SourceCapabilities {
        if asks == asksAtLastConnect, !connectedBeforeAsked.isEmpty {
            // The first request since the source was last connected.
            connectedBeforeAsked[connectedBeforeAsked.count - 1] = true
        }
        asks += 1
        // The answer is what the source could tell when it was asked, however long it takes to say so.
        let answer = table
        if let clock, let slowAsks, asks >= slowAsks.from {
            try? await clock.sleep(until: clock.now.advanced(by: slowAsks.takes), tolerance: nil)
        }
        return answer
    }

    func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        reads += 1
        guard !failsReads else { throw .readFailed }
        let answer = readings
        if let clock, let slowReads {
            try? await clock.sleep(until: clock.now.advanced(by: slowReads), tolerance: nil)
        }
        return answer
    }
}
