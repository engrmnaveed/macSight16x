// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

/// Turns a counter into a rate, as the network, disk and power sources will. The counter grows by 100 each second
/// of the test's clock, so every known rate is exactly 100.
actor CounterSource: MetricSource {
    static let rate: MetricName = "counter.rate"
    static let metric = MetricID(rate)

    nonisolated let id: MetricSourceID
    private let clock: ManualClock
    private let rule: SamplingRule
    private var previousCount: Double?
    private(set) var contexts: [SampleContext] = []

    init(_ id: MetricSourceID, clock: ManualClock, rule: SamplingRule = .standard) {
        self.id = id
        self.clock = clock
        self.rule = rule
    }

    func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: [Self.rate: .exact], rule: rule)
    }

    func sample(context: SampleContext) -> MetricReadings {
        contexts.append(context)
        let count = 100 * (clock.now.offset / .seconds(1))
        defer { previousCount = count }
        guard let previousCount, let elapsed = context.continuousElapsed else {
            return [Self.metric: .unknown(.notReported)]
        }
        return [Self.metric: .known((count - previousCount) / (elapsed / .seconds(1)))]
    }
}
