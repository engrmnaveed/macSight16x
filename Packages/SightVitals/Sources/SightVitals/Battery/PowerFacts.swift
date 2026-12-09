// SPDX-License-Identifier: Apache-2.0

/// Facts about the Mac's power hardware that are not numbers changing over time, kept by the sampler.
public struct PowerFacts: Sendable, Codable, Equatable {
    /// Whether the Mac has a battery of its own.
    public let hasBattery: Bool
    /// The connected power adapter, or `nil` when none is connected.
    public let adapter: PowerAdapterFacts?

    /// Makes the facts.
    public init(hasBattery: Bool, adapter: PowerAdapterFacts?) {
        self.hasBattery = hasBattery
        self.adapter = adapter
    }

    /// The facts in one read of the power sources.
    init(_ snapshot: PowerSourcesSnapshot) {
        self.init(hasBattery: snapshot.battery != nil, adapter: snapshot.adapter)
    }
}

extension PowerFacts: VitalsFacts {
    /// The power source.
    public static var source: MetricSourceID {
        PowerMetric.source
    }
}
