// SPDX-License-Identifier: Apache-2.0

/// What an address alone says about where a connection goes (destinations.md §4).
///
/// It is worked out from the address and never from a name: a program can call anything `localhost`.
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
}

public extension InternetAddress {
    /// What the address alone says about where a connection goes.
    var addressClass: AddressClass {
        let octets = octets
        switch family {
        case .ipv4:
            return Self.classOfIPv4(octets)
        case .ipv6:
            // `::1`: fifteen zero bytes and a one. `::`: sixteen zero bytes.
            if octets.prefix(15).allSatisfy({ $0 == 0 }) {
                switch octets[15] {
                case 1: return .thisMacOnly
                case 0: return .unspecified
                default: return .other
                }
            }
            // An IPv4-mapped address, `::ffff:0:0/96`: ten zero bytes and two of 0xFF, then the IPv4 address. No
            // other IPv6 form is read as IPv4.
            if octets.prefix(10).allSatisfy({ $0 == 0 }), octets[10] == 0xFF, octets[11] == 0xFF {
                return Self.classOfIPv4(octets.suffix(4))
            }
            return .other
        }
    }

    /// The class of an IPv4 address from its four bytes: `127.0.0.0/8` is this Mac only, `0.0.0.0` unspecified.
    private static func classOfIPv4(_ octets: some Collection<UInt8>) -> AddressClass {
        if octets.first == 127 {
            return .thisMacOnly
        }
        return octets.allSatisfy { $0 == 0 } ? .unspecified : .other
    }
}
