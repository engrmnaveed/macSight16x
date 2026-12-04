// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one network interface is, read when someone asks: its name and kind, whether it is up, and its addresses.
///
/// The addresses are the ones assigned to the interface on this Mac, not the public address the internet sees.
/// They are private data: printing or dumping facts shows a placeholder in their place.
public struct NetworkInterfaceFacts: Sendable, Codable, Equatable {
    /// The interface's name, such as `en0`. Untrusted text.
    public let name: ObservedString

    /// What kind of port it is, or unknown when System Configuration did not answer.
    public let kind: Observed<NetworkInterfaceKind>

    /// Whether the interface is up (`IFF_UP`).
    public let isUp: Bool

    /// Its IPv4 addresses, in dotted form, such as `192.0.2.10`.
    public let ipv4Addresses: [NetworkAddress]

    /// Its IPv6 addresses, in shortest form with no zone, such as `2001:db8::10` or `fe80::1`.
    public let ipv6Addresses: [NetworkAddress]

    /// Describes an interface.
    public init(
        name: ObservedString,
        kind: Observed<NetworkInterfaceKind>,
        isUp: Bool,
        ipv4Addresses: [NetworkAddress],
        ipv6Addresses: [NetworkAddress]
    ) {
        self.name = name
        self.kind = kind
        self.isUp = isUp
        self.ipv4Addresses = ipv4Addresses
        self.ipv6Addresses = ipv6Addresses
    }
}

extension NetworkInterfaceFacts {
    /// The facts of every interface present, in the order the interface MIB listed them.
    static func list(
        interfaces: [NetworkInterfaceCounters],
        listed: Observed<[ObservedString: NetworkInterfaceKind]>,
        addresses: [ObservedString: NetworkAddressReader.Addresses]
    ) -> [NetworkInterfaceFacts] {
        interfaces.map { interface in
            NetworkInterfaceFacts(
                name: interface.name,
                kind: listed.map { NetworkInterfaceKind(listed: $0[interface.name], linkType: interface.linkType) },
                isUp: interface.isUp,
                ipv4Addresses: addresses[interface.name]?.ipv4 ?? [],
                ipv6Addresses: addresses[interface.name]?.ipv6 ?? []
            )
        }
    }
}
