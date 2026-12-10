// SPDX-License-Identifier: Apache-2.0

/// What an address alone says about where a connection goes (destinations.md §4).
///
/// It is worked out from the address and never from a name: a program can call anything `localhost`. The classes
/// are made of the blocks in `blocks`, the one definition of "this Mac" that the knowledge base and the policy both
/// use.
public enum AddressClass: Sendable, Hashable, CaseIterable {
    /// The Mac's own loopback: `127.0.0.0/8`, `::1`, and `127.0.0.0/8` written as an IPv4-mapped IPv6 address
    /// (`::ffff:127.0.0.0/104`). Traffic to it never leaves the Mac.
    case thisMacOnly
    /// The unspecified address: `0.0.0.0`, `::`, and `0.0.0.0` written as an IPv4-mapped IPv6 address
    /// (`::ffff:0.0.0.0`). Its meaning depends on the direction, which an address alone does not know: as the far
    /// end of an outbound connection it reaches this Mac; as the source of an inbound one it is the network.
    case unspecified
    /// Any other address. With no name, it is a bare, unrecognized address.
    case other

    /// The blocks the classes are made of, IPv4 first and loopback first in each family. An address is read with
    /// `ipv4MappedAsIPv4` first, so the IPv4 blocks hold their IPv4-mapped forms too. An address in none is `other`.
    public static let blocks: [AddressClassBlock] = [
        AddressClassBlock(first: .ipv4(127, 0, 0, 0), length: 8, addressClass: .thisMacOnly),
        AddressClassBlock(first: .ipv4(0, 0, 0, 0), length: 32, addressClass: .unspecified),
        AddressClassBlock(first: .ipv6(high: 0, low: 1), length: 128, addressClass: .thisMacOnly),
        AddressClassBlock(first: .ipv6(high: 0, low: 0), length: 128, addressClass: .unspecified),
    ]

    /// Whether an address of this class is this Mac when it is the far end of a flow in `direction`. Loopback is,
    /// either way. The unspecified addresses are only as the far end of an outbound flow: a program that connects to
    /// one reaches this Mac, but a packet whose source is one comes from the network, as a DHCP client's does.
    public func isThisMac(asFarEndOf direction: Direction) -> Bool {
        switch self {
        case .thisMacOnly: true
        case .unspecified: direction == .outbound
        case .other: false
        }
    }
}

public extension InternetAddress {
    /// What the address alone says about where a connection goes: the class of the first block of
    /// `AddressClass.blocks` that holds it, once an IPv4-mapped address is read as IPv4.
    var addressClass: AddressClass {
        let read = ipv4MappedAsIPv4
        return AddressClass.blocks.first { $0.contains(read) }?.addressClass ?? .other
    }
}
