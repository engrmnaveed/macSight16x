// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// An interface description block: an interface packets were captured on, and how its packets are recorded.
///
/// Interfaces are numbered from zero in the order a section describes them, and a packet names its interface by that
/// number. All text is untrusted.
public struct PcapngInterface: Sendable, Hashable, Codable {
    /// An IPv4 address of the interface and its network mask (`if_IPv4addr`).
    public struct IPv4Address: Sendable, Hashable, Codable {
        /// The address. Always IPv4 when read; the writer refuses anything else.
        public var address: InternetAddress
        /// The network mask, written as an address. Always IPv4 when read; the writer refuses anything else.
        public var netmask: InternetAddress

        /// An address and its mask.
        public init(address: InternetAddress, netmask: InternetAddress) {
            self.address = address
            self.netmask = netmask
        }
    }

    /// An IPv6 address of the interface and its prefix length (`if_IPv6addr`).
    public struct IPv6Address: Sendable, Hashable, Codable {
        /// The address. Always IPv6 when read; the writer refuses anything else.
        public var address: InternetAddress
        /// The prefix length in bits. The reader keeps what the file says; the writer refuses more than 128.
        public var prefixLength: UInt8

        /// An address and its prefix length.
        public init(address: InternetAddress, prefixLength: UInt8) {
            self.address = address
            self.prefixLength = prefixLength
        }
    }

    /// What the interface's packets start with.
    public var linkType: PcapngLinkType
    /// The most bytes of a packet that were kept, or 0 for no limit.
    public var snapLength: UInt32
    /// `if_name`: the interface's name on the capturing machine.
    public var name: ObservedString?
    /// `if_description`: a description of the interface.
    public var interfaceDescription: ObservedString?
    /// `if_IPv4addr`, in the order they appear.
    public var ipv4Addresses: [IPv4Address]
    /// `if_IPv6addr`, in the order they appear.
    public var ipv6Addresses: [IPv6Address]
    /// `if_MACaddr`: six bytes. The writer refuses another length.
    public var macAddress: [UInt8]?
    /// `if_EUIaddr`: eight bytes. The writer refuses another length.
    public var euiAddress: [UInt8]?
    /// `if_speed`, in bits per second, when sending and receiving run at the same speed.
    public var speed: UInt64?
    /// `if_tsresol`: the unit of its packets' timestamps. Not stated means microseconds.
    public var timestampResolution: PcapngTimestampResolution?
    /// `if_os`: the operating system of the machine the interface is on.
    public var operatingSystem: ObservedString?
    /// `if_fcslen`: the length of the frame check sequence.
    public var frameCheckLength: UInt8?
    /// `if_tsoffset`: seconds to add to its packets' timestamps. Not stated means none.
    public var timestampOffset: Int64?
    /// `if_hardware`: a description of the interface's hardware.
    public var hardware: ObservedString?
    /// `if_txspeed`, in bits per second.
    public var transmitSpeed: UInt64?
    /// `if_rxspeed`, in bits per second.
    public var receiveSpeed: UInt64?
    /// `if_iana_tzname`: the name of a time zone.
    public var timeZoneName: ObservedString?
    /// `opt_comment`, in the order they appear.
    public var comments: [ObservedString]
    /// Custom options, in the order they appear.
    public var custom: [PcapngCustomOption]
    /// Options this package does not interpret, such as `if_tzone` and `if_filter`, in the order they appear.
    public var others: [PcapngOption]

    /// An interface description.
    public init(
        linkType: PcapngLinkType,
        snapLength: UInt32 = 0,
        name: ObservedString? = nil,
        interfaceDescription: ObservedString? = nil,
        ipv4Addresses: [IPv4Address] = [],
        ipv6Addresses: [IPv6Address] = [],
        macAddress: [UInt8]? = nil,
        euiAddress: [UInt8]? = nil,
        speed: UInt64? = nil,
        timestampResolution: PcapngTimestampResolution? = nil,
        operatingSystem: ObservedString? = nil,
        frameCheckLength: UInt8? = nil,
        timestampOffset: Int64? = nil,
        hardware: ObservedString? = nil,
        transmitSpeed: UInt64? = nil,
        receiveSpeed: UInt64? = nil,
        timeZoneName: ObservedString? = nil,
        comments: [ObservedString] = [],
        custom: [PcapngCustomOption] = [],
        others: [PcapngOption] = []
    ) {
        self.linkType = linkType
        self.snapLength = snapLength
        self.name = name
        self.interfaceDescription = interfaceDescription
        self.ipv4Addresses = ipv4Addresses
        self.ipv6Addresses = ipv6Addresses
        self.macAddress = macAddress
        self.euiAddress = euiAddress
        self.speed = speed
        self.timestampResolution = timestampResolution
        self.operatingSystem = operatingSystem
        self.frameCheckLength = frameCheckLength
        self.timestampOffset = timestampOffset
        self.hardware = hardware
        self.transmitSpeed = transmitSpeed
        self.receiveSpeed = receiveSpeed
        self.timeZoneName = timeZoneName
        self.comments = comments
        self.custom = custom
        self.others = others
    }
}
