// SPDX-License-Identifier: Apache-2.0

import SightNet

/// The value of a `tls:` term.
public enum FilterTLS: Sendable, Hashable {
    /// `none`: a connection known to use no TLS.
    case notUsed
    /// A version, compared: `1.0`, `1.1`, `1.2` or `1.3`.
    case version(FilterComparison<TLSProtocolVersion>)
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
        guard scalars.count <= 3 else { return nil }
        self.init(rawValue: FilterScalars.asciiLowercased(scalars))
    }
}
