// SPDX-License-Identifier: Apache-2.0

/// The network interfaces present, as facts: kept by the sampler, read through `VitalsProvider.facts(_:)`.
public struct NetworkFacts: VitalsFacts, Sendable, Decodable, Equatable {
    /// The network source.
    public static var source: MetricSourceID {
        NetworkMetrics.source
    }

    /// Every interface present: its kind, whether it is up, and its addresses. The interfaces are in the order of
    /// their names' text, and each one's IPv4 and IPv6 addresses in the order of their text. The order the system
    /// listed them in is not kept, so the same interfaces and addresses listed in another order are the same facts.
    public let interfaces: [NetworkInterfaceFacts]

    /// Makes the facts, with the interfaces and their addresses in order.
    public init(interfaces: [NetworkInterfaceFacts]) {
        self.interfaces = interfaces
            .sorted { $0.name.sortsBefore($1.name) }
            .map { interface in
                NetworkInterfaceFacts(
                    name: interface.name,
                    kind: interface.kind,
                    isUp: interface.isUp,
                    ipv4Addresses: interface.ipv4Addresses.sorted { $0.text < $1.text },
                    ipv6Addresses: interface.ipv6Addresses.sorted { $0.text < $1.text }
                )
            }
    }

    private enum CodingKeys: String, CodingKey {
        case interfaces
    }

    /// Decodes the facts, with the interfaces and their addresses in order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(interfaces: container.decode([NetworkInterfaceFacts].self, forKey: .interfaces))
    }
}
