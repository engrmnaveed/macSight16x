// SPDX-License-Identifier: Apache-2.0

/// What an address alone says about where a connection goes (destinations.md §4).
///
/// It is worked out from the address and never from a name: a program can call anything `localhost`.
public enum AddressClass: Sendable, Hashable, CaseIterable {
    /// The Mac's own loopback: `127.0.0.0/8`, `::1`, and `127.0.0.0/8` written as an IPv4-mapped IPv6 address
    /// (`::ffff:127.0.0.0/104`). Traffic to it never leaves the Mac.
    case thisMacOnly
    /// Any other address. With no name, it is a bare, unrecognized address.
    case other
}

public extension InternetAddress {
    /// What the address alone says about where a connection goes.
    var addressClass: AddressClass {
        let octets = octets
        switch family {
        case .ipv4:
            return octets[0] == 127 ? .thisMacOnly : .other
        case .ipv6:
            // `::1`: fifteen zero bytes and a one.
            if octets.prefix(15).allSatisfy({ $0 == 0 }), octets[15] == 1 {
                return .thisMacOnly
            }
            // `::ffff:127.0.0.0/104`: ten zero bytes, two of 0xFF, and 127. No other IPv6 form is read as IPv4.
            if octets.prefix(10).allSatisfy({ $0 == 0 }), octets[10] == 0xFF, octets[11] == 0xFF, octets[12] == 127 {
                return .thisMacOnly
            }
            return .other
        }
    }
}
