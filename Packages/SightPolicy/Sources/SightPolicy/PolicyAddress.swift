// SPDX-License-Identifier: Apache-2.0

import SightNet

/// An address as matching compares it: its family and its bits, held in two words so that a comparison allocates
/// nothing.
struct PolicyAddress: Sendable, Hashable {
    /// The family.
    let family: InternetAddress.Family

    /// The first 64 bits of an IPv6 address; zero for IPv4.
    let high: UInt64

    /// The last 64 bits of an IPv6 address, or the 32 bits of an IPv4 address in the low half.
    let low: UInt64

    /// The bits an IPv4-mapped address has in its low word above the IPv4 address.
    private static let mappedMarker: UInt64 = 0xFFFF

    init(family: InternetAddress.Family, high: UInt64, low: UInt64) {
        self.family = family
        self.high = high
        self.low = low
    }

    /// The address's bits as they are, with no mapping.
    init(unmapped address: InternetAddress) {
        var high: UInt64 = 0
        var low: UInt64 = 0
        for (index, byte) in address.octets.enumerated() {
            if address.family == .ipv6, index < 8 {
                high = high << 8 | UInt64(byte)
            } else {
                low = low << 8 | UInt64(byte)
            }
        }
        self.init(family: address.family, high: high, low: low)
    }

    /// The address as matching compares it: an IPv4-mapped IPv6 address (`::ffff:0:0/96`) becomes its IPv4 address.
    /// Nothing else is translated: `64:ff9b::/96` and the deprecated IPv4-compatible form stay IPv6.
    init(_ address: InternetAddress) {
        self = PolicyAddress(unmapped: address).mapped
    }

    /// This address with an IPv4-mapped IPv6 address read as its IPv4 address.
    var mapped: PolicyAddress {
        guard family == .ipv6, high == 0, low >> 32 == Self.mappedMarker else { return self }
        return PolicyAddress(family: .ipv4, high: 0, low: low & 0xFFFF_FFFF)
    }

    /// The IPv4 address an IPv6 address in the well-known NAT64 prefix `64:ff9b::/96` carries, or `nil`. A network's
    /// own NAT64 prefix is not known here and is not read.
    var nat64: PolicyAddress? {
        guard family == .ipv6, high == Self.nat64High, low >> 32 == 0 else { return nil }
        return PolicyAddress(family: .ipv4, high: 0, low: low)
    }

    /// The first 64 bits of the well-known NAT64 prefix `64:ff9b::/96` (RFC 6052); the next 32 bits are zero.
    private static let nat64High: UInt64 = 0x0064_FF9B_0000_0000

    /// The address as a provider would report it: IPv4 as four bytes, IPv6 as sixteen.
    var internetAddress: InternetAddress {
        switch family {
        case .ipv4:
            .ipv4(
                UInt8(truncatingIfNeeded: low >> 24),
                UInt8(truncatingIfNeeded: low >> 16),
                UInt8(truncatingIfNeeded: low >> 8),
                UInt8(truncatingIfNeeded: low)
            )
        case .ipv6:
            .ipv6(high: high, low: low)
        }
    }
}
