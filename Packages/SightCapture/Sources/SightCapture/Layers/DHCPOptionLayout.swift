// SPDX-License-Identifier: Apache-2.0

/// How the value of a DHCP option is laid out, for the options of RFC 2132 §3 to §9 and the authentication of RFC 3118.
enum DHCPOptionLayout: Equatable {
    /// One IPv4 address.
    case address(LayerFieldName.DHCP)
    /// IPv4 addresses, in groups of so many, at least one group.
    case addresses(LayerFieldName.DHCP, each: Int = 1)
    /// IPv4 addresses, or none.
    case addressesOrNone(LayerFieldName.DHCP)
    /// One number of so many bytes.
    case number(LayerFieldName.DHCP, bytes: Int)
    /// Numbers of so many bytes each, at least one.
    case numbers(LayerFieldName.DHCP, bytes: Int)
    /// Text of at least one byte. RFC 2132 §2 has its reader drop any zeros that end it.
    case text(LayerFieldName.DHCP)
    /// Bytes, at least one.
    case bytes(LayerFieldName.DHCP)
    /// A client identifier: a type of one byte, then at least one more.
    case identifier
    /// Bytes that may be a password.
    case secret

    /// Whether a value of this length can have the layout.
    func takes(_ length: Int) -> Bool {
        switch self {
        case .address: length == 4
        case let .addresses(_, each): length > 0 && length % (4 * each) == 0
        case .addressesOrNone: length % 4 == 0
        case let .number(_, bytes): length == bytes
        case let .numbers(_, bytes): length > 0 && length % bytes == 0
        case .text, .bytes: length > 0
        case .identifier: length > 1
        case .secret: true
        }
    }

    /// The code of the byte that fills space. It has no length (RFC 2132 §3.1).
    static let pad: UInt8 = 0
    /// The code of the byte that ends the options. It has no length (RFC 2132 §3.2).
    static let end: UInt8 = 255
    /// The code of the option that says whether the two name fields hold options.
    static let overload: UInt8 = 52
    /// The code of the option that authenticates the message.
    static let authentication: UInt8 = 90

    /// The layout of each option that has one here, by its code.
    static let all: [UInt8: DHCPOptionLayout] = [
        // §3: the vendor extensions of RFC 1497.
        1: .address(.subnetMask),
        2: .number(.timeOffset, bytes: 4),
        3: .addresses(.router),
        // Time, name (IEN 116), domain name, log, cookie, LPR, Impress and resource location servers.
        4: .addresses(.optionAddress),
        5: .addresses(.optionAddress),
        6: .addresses(.nameServer),
        7: .addresses(.optionAddress),
        8: .addresses(.optionAddress),
        9: .addresses(.optionAddress),
        10: .addresses(.optionAddress),
        11: .addresses(.optionAddress),
        12: .text(.hostName),
        // The boot file's size in blocks of 512 bytes, and where to dump the client's memory.
        13: .number(.optionNumber, bytes: 2),
        14: .text(.optionText),
        15: .text(.domainName),
        // The swap server, the root disk's path, and a file with more options.
        16: .address(.optionAddress),
        17: .text(.optionText),
        18: .text(.optionText),

        // §4: IP on the client. Forwarding, routing by source, the policy filter's addresses and masks, the largest
        // packet put together, the time to live, and the path MTU's timeout and table.
        19: .number(.optionNumber, bytes: 1),
        20: .number(.optionNumber, bytes: 1),
        21: .addresses(.optionAddress, each: 2),
        22: .number(.optionNumber, bytes: 2),
        23: .number(.optionNumber, bytes: 1),
        24: .number(.optionNumber, bytes: 4),
        25: .numbers(.optionNumber, bytes: 2),

        // §5: IP on one interface. All subnets local, finding and giving masks, finding routers, where to ask for them,
        // and static routes' destinations and routers.
        26: .number(.interfaceMTU, bytes: 2),
        27: .number(.optionNumber, bytes: 1),
        28: .address(.broadcastAddress),
        29: .number(.optionNumber, bytes: 1),
        30: .number(.optionNumber, bytes: 1),
        31: .number(.optionNumber, bytes: 1),
        32: .address(.optionAddress),
        33: .addresses(.optionAddress, each: 2),

        // §6 and §7: the link, and TCP. Trailers, the ARP cache's timeout, Ethernet's framing, the time to live, and
        // how often to keep a connection alive and whether with a byte of data.
        34: .number(.optionNumber, bytes: 1),
        35: .number(.optionNumber, bytes: 4),
        36: .number(.optionNumber, bytes: 1),
        37: .number(.optionNumber, bytes: 1),
        38: .number(.optionNumber, bytes: 4),
        39: .number(.optionNumber, bytes: 1),

        // §8: services. NIS, NTP, NetBIOS, the X Window System, NIS+, mobile IP's home agents, and the servers for
        // mail (SMTP, POP3), news, the web, finger, chat (IRC) and StreetTalk.
        40: .text(.optionText),
        41: .addresses(.optionAddress),
        42: .addresses(.timeServer),
        43: .bytes(.vendorInformation),
        44: .addresses(.optionAddress),
        45: .addresses(.optionAddress),
        46: .number(.optionNumber, bytes: 1),
        47: .text(.optionText),
        48: .addresses(.optionAddress),
        49: .addresses(.optionAddress),
        64: .text(.optionText),
        65: .addresses(.optionAddress),
        68: .addressesOrNone(.optionAddress),
        69: .addresses(.optionAddress),
        70: .addresses(.optionAddress),
        71: .addresses(.optionAddress),
        72: .addresses(.optionAddress),
        73: .addresses(.optionAddress),
        74: .addresses(.optionAddress),
        75: .addresses(.optionAddress),
        76: .addresses(.optionAddress),

        // §9: DHCP itself.
        50: .address(.requestedAddress),
        51: .number(.leaseTime, bytes: 4),
        overload: .number(.overload, bytes: 1),
        53: .number(.messageType, bytes: 1),
        54: .address(.serverIdentifier),
        55: .numbers(.requestedOption, bytes: 1),
        56: .text(.message),
        57: .number(.maximumMessageSize, bytes: 2),
        58: .number(.renewalTime, bytes: 4),
        59: .number(.rebindingTime, bytes: 4),
        60: .text(.vendorClass),
        61: .identifier,
        66: .text(.bootServerName),
        67: .text(.bootFileName),

        // RFC 3118 §4: with protocol 0 it is a token "such as a plain-text password".
        authentication: .secret,
    ]
}
