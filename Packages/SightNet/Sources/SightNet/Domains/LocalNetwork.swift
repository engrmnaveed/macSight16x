// SPDX-License-Identifier: Apache-2.0

/// The kind of local network an address is of, by the address alone (destinations.md §4).
///
/// It is for the words a screen uses, and is a second question beside `AddressClass`: an address of a local network
/// is `other` there, so nothing the policy decides or the store keeps reads this. It never says whose a network is,
/// or that a device on it is safe.
public enum LocalNetwork: Sendable, Hashable, CaseIterable {
    /// A link-local address: `169.254.0.0/16` (RFC 3927) and `fe80::/10` (RFC 4291). A router must not pass it on, so
    /// its holder should be on a network this Mac is attached to, or be this Mac itself.
    case linkLocal
    /// A private address: `10.0.0.0/8`, `172.16.0.0/12` and `192.168.0.0/16` (RFC 1918), and `fc00::/7` (RFC 4193).
    /// The same ones are used in homes and companies, by VPNs, and by virtual machines on this Mac.
    case privateUse

    /// The blocks the kind is made of, IPv4 first. The range carriers share between their customers
    /// (`100.64.0.0/10`, RFC 6598) is in neither kind: nothing says whose network it is.
    private var blocks: [(first: InternetAddress, length: UInt8)] {
        switch self {
        case .linkLocal: [
                (.ipv4(169, 254, 0, 0), 16),
                (.ipv6(high: 0xFE80_0000_0000_0000, low: 0), 10),
            ]
        case .privateUse: [
                (.ipv4(10, 0, 0, 0), 8),
                (.ipv4(172, 16, 0, 0), 12),
                (.ipv4(192, 168, 0, 0), 16),
                (.ipv6(high: 0xFC00_0000_0000_0000, low: 0), 7),
            ]
        }
    }

    /// Whether an address is of this kind, read as it is: the caller reads an IPv4-mapped address as IPv4 first.
    fileprivate func holds(_ address: InternetAddress) -> Bool {
        blocks.contains { address.hasPrefix($0.first, length: $0.length) }
    }
}

public extension InternetAddress {
    /// The kind of local network the address is of, once an IPv4-mapped address is read as IPv4, or `nil` for any
    /// other address.
    var localNetwork: LocalNetwork? {
        let read = ipv4MappedAsIPv4
        return LocalNetwork.allCases.first { $0.holds(read) }
    }
}
