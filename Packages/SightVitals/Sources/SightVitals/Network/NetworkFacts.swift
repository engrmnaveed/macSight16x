// SPDX-License-Identifier: Apache-2.0

/// The network interfaces present, as facts: kept by the sampler, read through `VitalsProvider.facts(_:)`.
public struct NetworkFacts: VitalsFacts, Sendable, Codable, Equatable {
    /// The network source.
    public static var source: MetricSourceID {
        NetworkMetrics.source
    }

    /// Every interface present: its kind, whether it is up, and its addresses.
    public let interfaces: [NetworkInterfaceFacts]

    /// Makes the facts.
    public init(interfaces: [NetworkInterfaceFacts]) {
        self.interfaces = interfaces
    }
}
