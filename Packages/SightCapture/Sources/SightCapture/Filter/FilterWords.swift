// SPDX-License-Identifier: Apache-2.0

import SightNet

/// The value of a `tls:` term.
public enum FilterTLS: Sendable, Hashable {
    /// `none`: a connection known to use no TLS.
    case notUsed
    /// A version, compared.
    case version(FilterComparison<FilterTLSVersion>)
}

/// A TLS version the filter language names, written as its raw value. Only these four exist, so every `tls:` value
/// prints as text that reads back; a version seen on the wire that the language does not name has no filter value.
public enum FilterTLSVersion: String, Sendable, Hashable, CaseIterable, Comparable {
    /// TLS 1.0.
    case tls10 = "1.0"
    /// TLS 1.1.
    case tls11 = "1.1"
    /// TLS 1.2.
    case tls12 = "1.2"
    /// TLS 1.3.
    case tls13 = "1.3"

    /// The filter's name for a version seen on the wire, or `nil` for one it does not name, such as SSL 3.0.
    public init?(_ version: TLSProtocolVersion) {
        guard let named = Self.allCases.first(where: { $0.protocolVersion == version }) else { return nil }
        self = named
    }

    /// The version as it is written on the wire.
    public var protocolVersion: TLSProtocolVersion {
        switch self {
        case .tls10: .tls10
        case .tls11: .tls11
        case .tls12: .tls12
        case .tls13: .tls13
        }
    }

    /// Orders versions as their wire values do.
    public static func < (lhs: FilterTLSVersion, rhs: FilterTLSVersion) -> Bool {
        lhs.protocolVersion < rhs.protocolVersion
    }
}

/// The value of a `verdict:` term: a verdict word as the row shows it, written in lower case with hyphens.
public enum FilterVerdict: String, Sendable, Hashable, CaseIterable {
    /// In scope.
    case inScope = "in-scope"
    /// Allowed.
    case allowed
    /// New.
    case new
    /// Noted.
    case noted
    /// Held.
    case held
    /// Stopped, by a rule or by the person; it covers `stopped-by-you` when matched.
    case stopped
    /// Stopped by the person.
    case stoppedByYou = "stopped-by-you"
    /// Seen only.
    case seenOnly = "seen-only"
}

/// The value of a `protocol:` term: a protocol at any layer.
public enum FilterProtocol: String, Sendable, Hashable, CaseIterable {
    /// Ethernet.
    case ethernet
    /// ARP.
    case arp
    /// IPv4.
    case ipv4
    /// IPv6.
    case ipv6
    /// ICMP.
    case icmp
    /// ICMPv6.
    case icmpv6
    /// TCP.
    case tcp
    /// UDP.
    case udp
    /// DNS.
    case dns
    /// Multicast DNS.
    case mdns
    /// DHCP.
    case dhcp
    /// TLS.
    case tls
    /// HTTP.
    case http
    /// QUIC.
    case quic
}

/// One of the three words that join terms: `and`, `or`, `not`, in any ASCII case.
public enum FilterKeyword: String, Sendable, Hashable, CaseIterable {
    /// Both sides must match. Writing two terms side by side means the same.
    case and
    /// Either side may match.
    case or // swiftlint:disable:this identifier_name
    /// What follows must not match.
    case not

    /// The keyword a bare word is, in any ASCII case, or `nil`.
    init?(word scalars: [Unicode.Scalar]) {
        guard scalars.count <= 3, let keyword = FilterScalars.named(scalars, in: Self.allCases, name: \.rawValue) else {
            return nil
        }
        self = keyword
    }
}
