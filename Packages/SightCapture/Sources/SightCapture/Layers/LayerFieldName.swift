// SPDX-License-Identifier: Apache-2.0

/// Which field of which protocol a field is.
///
/// The names are fixed, so a label and an explanation can be written for every one, and a switch over them fails to
/// build when one is missing. Each protocol's names are its own, listed in `allCases`.
public enum LayerFieldName: Sendable, Hashable {
    /// A field of an Ethernet frame.
    case ethernet(Ethernet)
    /// A field of an ARP message.
    case arp(ARP)
    /// A field of an IPv4 header.
    case ipv4(IPv4)
    /// A field of an IPv6 header or of one of its extension headers.
    case ipv6(IPv6)
    /// A field of an ICMP message for IPv4.
    case icmp(ICMP)
    /// A field of an ICMP message for IPv6.
    case icmpv6(ICMPv6)
    /// A field of a TCP header.
    case tcp(TCP)
    /// A field of a UDP header.
    case udp(UDP)
    /// A field of a DHCP message.
    case dhcp(DHCP)
    /// A field of an HTTP message's first line or headers.
    case http(HTTP)
    /// Bytes after what the layer carries, which belong to none of its fields: an Ethernet frame's padding and check
    /// sequence, or bytes past a length that ends sooner.
    case trailer
    /// The layer's bytes that were left when decoding stopped.
    case undecoded

    /// The fields of an Ethernet frame.
    public enum Ethernet: String, Sendable, Hashable, CaseIterable {
        /// The address the frame is for.
        case destination
        /// The address the frame comes from.
        case source
        /// A VLAN tag: a group.
        case tag
        /// The type that says a tag follows.
        case tagType
        /// A tag's priority.
        case tagPriority
        /// Whether a tag says the frame may be dropped first.
        case tagDropEligible
        /// The VLAN a tag names.
        case tagVLAN
        /// The protocol the frame carries.
        case type
        /// The length of what the frame carries, in a frame that states it in place of a type.
        case length
    }

    /// The fields of an ARP message.
    public enum ARP: String, Sendable, Hashable, CaseIterable {
        /// The kind of hardware address: 1 for Ethernet.
        case hardwareType
        /// The kind of protocol address: 0x0800 for IPv4.
        case protocolType
        /// How long a hardware address is.
        case hardwareLength
        /// How long a protocol address is.
        case protocolLength
        /// What the message does: 1 asks, 2 answers.
        case operation
        /// The sender's hardware address.
        case senderHardware
        /// The sender's protocol address.
        case senderProtocol
        /// The target's hardware address, not known yet in a question.
        case targetHardware
        /// The target's protocol address: the one asked about.
        case targetProtocol
    }

    /// The fields of an IPv4 header.
    public enum IPv4: String, Sendable, Hashable, CaseIterable {
        /// 4.
        case version
        /// The header's length, options included.
        case headerLength
        /// The service the packet asks for (RFC 2474).
        case differentiatedServices
        /// Whether a router on the way was congested (RFC 3168).
        case congestion
        /// The packet's length, header included.
        case totalLength
        /// A number the fragments of one packet share.
        case identification
        /// The three flags: a group.
        case flags
        /// A flag kept for later use.
        case reservedFlag
        /// Whether routers must not split the packet.
        case dontFragment
        /// Whether more fragments of the packet follow.
        case moreFragments
        /// Where this fragment's bytes belong in the packet.
        case fragmentOffset
        /// How many more routers may pass the packet on.
        case timeToLive
        /// The protocol the packet carries.
        case `protocol`
        /// The header's checksum, as written. It is not checked.
        case checksum
        /// The address the packet comes from.
        case source
        /// The address the packet is for.
        case destination
        /// The header's options: a group.
        case options
        /// One option: a group.
        case option
        /// An option's type.
        case optionType
        /// An option's length, its type and length included.
        case optionLength
        /// What an option holds.
        case optionData
        /// Bytes after the last option that fill the header.
        case optionPadding
        /// Options past the most that are read (`LayerLimits.options`).
        case optionsNotRead
    }

    /// The fields of an IPv6 header and its extension headers.
    public enum IPv6: String, Sendable, Hashable, CaseIterable {
        /// 6.
        case version
        /// The service the packet asks for (RFC 2474).
        case differentiatedServices
        /// Whether a router on the way was congested (RFC 3168).
        case congestion
        /// A number the packets of one flow share.
        case flowLabel
        /// The length of what follows the header, extension headers included.
        case payloadLength
        /// What follows this header: an extension header or the protocol the packet carries.
        case nextHeader
        /// How many more routers may pass the packet on.
        case hopLimit
        /// The address the packet comes from.
        case source
        /// The address the packet is for.
        case destination
        /// A Hop-by-Hop Options header: a group.
        case hopByHopOptions
        /// A Destination Options header: a group.
        case destinationOptions
        /// A Routing header: a group.
        case routing
        /// A Fragment header: a group.
        case fragment
        /// An Authentication Header (RFC 4302): a group.
        case authentication
        /// An extension header's length.
        case headerLength
        /// One option: a group.
        case option
        /// An option's type.
        case optionType
        /// The length of an option's data.
        case optionLength
        /// What an option holds.
        case optionData
        /// The packet's length after its header, when it is too long for the header to say (RFC 2675).
        case jumboLength
        /// Options past the most that are read (`LayerLimits.options`).
        case optionsNotRead
        /// A Routing header's kind.
        case routingType
        /// How many stops of its route the packet has still to make.
        case segmentsLeft
        /// The rest of a Routing header, which its kind defines.
        case routingData
        /// Bits or bytes kept for later use.
        case reserved
        /// Where this fragment's bytes belong in the packet.
        case fragmentOffset
        /// Whether more fragments of the packet follow.
        case moreFragments
        /// A number the fragments of one packet share.
        case identification
        /// Which agreement between the two ends an Authentication Header belongs to.
        case securityParameters
        /// An Authentication Header's place in its sequence.
        case sequence
        /// An Authentication Header's check value.
        case checkValue
    }

    /// The fields of an ICMP message for IPv4.
    public enum ICMP: String, Sendable, Hashable, CaseIterable {
        /// What the message is.
        case type
        /// Which case of its type it is.
        case code
        /// The message's checksum, as written. It is not checked.
        case checksum
        /// A number that ties an answer to its question.
        case identifier
        /// Which question of a series it is.
        case sequence
        /// The largest packet the next network takes (RFC 1191).
        case nextHopMTU
        /// The length of the packet quoted, when the message says it (RFC 4884); 0 when it does not.
        case quotedLength
        /// The byte of the quoted packet that is at fault.
        case pointer
        /// The router to use instead.
        case gateway
        /// When the question was sent.
        case originateTimestamp
        /// When the question arrived.
        case receiveTimestamp
        /// When the answer was sent.
        case transmitTimestamp
        /// Bytes the message does not use.
        case unused
    }

    /// The fields of an ICMP message for IPv6, with those of Neighbor Discovery (RFC 4861).
    public enum ICMPv6: String, Sendable, Hashable, CaseIterable {
        /// What the message is.
        case type
        /// Which case of its type it is.
        case code
        /// The message's checksum, as written. It is not checked.
        case checksum
        /// A number that ties an answer to its question.
        case identifier
        /// Which question of a series it is.
        case sequence
        /// The largest packet the next network takes.
        case mtu
        /// The length of the packet quoted, when the message says it (RFC 4884); 0 when it does not.
        case quotedLength
        /// The byte of the quoted packet that is at fault.
        case pointer
        /// Bits or bytes the message does not use.
        case reserved
        /// The hop limit a router suggests.
        case hopLimit
        /// Whether addresses come from DHCPv6.
        case managedAddresses
        /// Whether other settings come from DHCPv6.
        case otherSettings
        /// Whether the router is a home agent for devices that move between networks (RFC 6275).
        case isHomeAgent
        /// How the router ranks among others: 1 above them, 0 like them, 3 below them (RFC 4191).
        case routerPreference
        /// Whether a proxy passed the message on from a router on another link (RFC 4389).
        case isProxy
        /// How long the router may be used, in seconds.
        case routerLifetime
        /// How long a neighbor counts as reachable, in milliseconds.
        case reachableTime
        /// How long to wait before asking again, in milliseconds.
        case retransmitTime
        /// Whether the sender is a router.
        case isRouter
        /// Whether the message answers a question.
        case isSolicited
        /// Whether it replaces what is known of the address.
        case isOverride
        /// The address asked about, or answered for.
        case target
        /// The address a redirect is about.
        case destination
        /// One Neighbor Discovery option: a group.
        case option
        /// An option's type.
        case optionType
        /// An option's length, its type and length included.
        case optionLength
        /// What an option holds.
        case optionData
        /// The hardware address an option gives.
        case hardwareAddress
        /// How many bits of a prefix count.
        case prefixLength
        /// Whether the prefix's addresses are on this network.
        case isOnLink
        /// Whether a device may make itself an address from the prefix.
        case isAutonomous
        /// How long the prefix is valid, in seconds.
        case validLifetime
        /// How long addresses from the prefix are preferred, in seconds.
        case preferredLifetime
        /// The prefix.
        case prefix
        /// Options past the most that are read (`LayerLimits.options`).
        case optionsNotRead
    }

    /// The fields of a TCP header.
    public enum TCP: String, Sendable, Hashable, CaseIterable {
        /// The sender's port.
        case sourcePort
        /// The receiver's port.
        case destinationPort
        /// The place of the segment's first byte in what the sender sends.
        case sequence
        /// The next byte the sender expects, when the ACK flag is set.
        case acknowledgment
        /// The header's length, options included.
        case headerLength
        /// Bits kept for later use.
        case reserved
        /// The nine flags: a group.
        case flags
        /// Congestion is told more exactly, or can be; with the two after it, a count once both sides agree (RFC 9768).
        case accurateCongestion
        /// The sender slowed down (RFC 3168).
        case congestionWindowReduced
        /// Congestion was seen, or can be told (RFC 3168).
        case congestionEcho
        /// The urgent pointer counts.
        case urgent
        /// The acknowledgment counts.
        case acknowledge
        /// The receiver should not wait for more before it hands the data on.
        case push
        /// The connection is broken off.
        case reset
        /// The connection opens.
        case synchronize
        /// The sender has no more to send.
        case finish
        /// How much more the sender will take.
        case window
        /// The segment's checksum, as written. It is not checked.
        case checksum
        /// Where urgent data ends.
        case urgentPointer
        /// The header's options: a group.
        case options
        /// One option: a group.
        case option
        /// An option's kind.
        case optionKind
        /// An option's length, its kind and length included.
        case optionLength
        /// What an option holds.
        case optionData
        /// The largest segment the sender takes.
        case maximumSegmentSize
        /// The power of two the window counts in (RFC 7323).
        case windowScale
        /// The start of a run of bytes the sender has already (RFC 2018).
        case receivedFrom
        /// The end of a run of bytes the sender has already (RFC 2018).
        case receivedTo
        /// The sender's clock (RFC 7323).
        case timestamp
        /// The clock value the sender returns (RFC 7323).
        case timestampEcho
        /// Bytes after the last option that fill the header.
        case optionPadding
        /// Options past the most that are read (`LayerLimits.options`).
        case optionsNotRead
    }

    /// The fields of a UDP header.
    public enum UDP: String, Sendable, Hashable, CaseIterable {
        /// The sender's port.
        case sourcePort
        /// The receiver's port.
        case destinationPort
        /// The datagram's length, header included.
        case length
        /// The datagram's checksum, as written, 0 when the sender made none. It is not checked.
        case checksum
    }
}
