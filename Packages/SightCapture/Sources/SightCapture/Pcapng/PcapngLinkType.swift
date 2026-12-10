// SPDX-License-Identifier: Apache-2.0

/// What an interface's packets start with, as a number from the link-layer type registry.
///
/// The values are those of the IETF draft "Link-Layer Types for PCAP-related Capture File Formats". Any 16-bit value
/// may appear in a file; the constants name the ones Sight is likely to write or meet.
public struct PcapngLinkType: RawRepresentable, Sendable, Hashable, Codable {
    /// The registry's number.
    public let rawValue: UInt16

    /// Wraps a registry number.
    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    /// BSD loopback encapsulation.
    public static let null = PcapngLinkType(rawValue: 0)
    /// IEEE 802.3 Ethernet.
    public static let ethernet = PcapngLinkType(rawValue: 1)
    /// IPv4 or IPv6 with no link-layer header.
    public static let raw = PcapngLinkType(rawValue: 101)
    /// OpenBSD loopback encapsulation.
    public static let loop = PcapngLinkType(rawValue: 108)
    /// IPv4 with no link-layer header.
    public static let ipv4 = PcapngLinkType(rawValue: 228)
    /// IPv6 with no link-layer header.
    public static let ipv6 = PcapngLinkType(rawValue: 229)
    /// Apple's PKTAP capture encapsulation.
    public static let pktap = PcapngLinkType(rawValue: 258)
}
