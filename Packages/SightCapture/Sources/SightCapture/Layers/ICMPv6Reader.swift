// SPDX-License-Identifier: Apache-2.0

/// ICMP for IPv6: errors and echo from RFC 4443 §2.1, §3 and §4, with the length of the quoted packet from RFC 4884
/// §4.4 and §4.5; and Neighbor Discovery, which does for IPv6 what ARP does for IPv4, from RFC 4861 §4, with the flags
/// of a router advertisement as RFC 5175 §3 lists them.
///
/// Errors are read as those for IPv4 are. A message of any other type is left as bytes after its first four.
extension LayerDecoder {
    mutating func readICMPv6(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        let type = try reader.number(1, .icmpv6(.type))
        try reader.number(1, .icmpv6(.code))
        try reader.number(2, .icmpv6(.checksum))
        var quotedLength = 0
        switch type {
        case 1, 3:
            quotedLength = try reader.size(1, .icmpv6(.quotedLength), unit: 8)
            try reader.number(3, .icmpv6(.reserved))
        case 2:
            try reader.number(4, .icmpv6(.mtu))
        case 4:
            try reader.number(4, .icmpv6(.pointer))
        case 128, 129:
            try reader.number(2, .icmpv6(.identifier))
            try reader.number(2, .icmpv6(.sequence))
            return .data(reader.rest)
        case 133 ... 137:
            try readNeighborDiscovery(type, &reader)
            return nil
        default:
            return .data(reader.rest)
        }
        return try Self.quoted(.ipv6, reader, length: quotedLength)
    }

    /// A Neighbor Discovery message after its checksum: router solicitation (133) and advertisement (134), neighbor
    /// solicitation (135) and advertisement (136), and redirect (137), each with options to its end.
    private mutating func readNeighborDiscovery(_ type: UInt64, _ reader: inout FieldReader) throws(LayerStop) {
        switch type {
        case 134:
            try reader.number(1, .icmpv6(.hopLimit))
            let flags = try reader.word(1)
            reader.flag(flags, 0, .icmpv6(.managedAddresses))
            reader.flag(flags, 1, .icmpv6(.otherSettings))
            reader.flag(flags, 2, .icmpv6(.isHomeAgent))
            reader.number(flags, 3 ..< 5, .icmpv6(.routerPreference))
            reader.flag(flags, 5, .icmpv6(.isProxy))
            reader.number(flags, 6 ..< 8, .icmpv6(.reserved))
            try reader.number(2, .icmpv6(.routerLifetime))
            try reader.number(4, .icmpv6(.reachableTime))
            try reader.number(4, .icmpv6(.retransmitTime))
        case 136:
            let flags = try reader.word(4)
            reader.flag(flags, 0, .icmpv6(.isRouter))
            reader.flag(flags, 1, .icmpv6(.isSolicited))
            reader.flag(flags, 2, .icmpv6(.isOverride))
            reader.number(flags, 3 ..< 32, .icmpv6(.reserved))
            try reader.address(.ipv6, .icmpv6(.target))
        default:
            try reader.number(4, .icmpv6(.reserved))
            if type != 133 {
                try reader.address(.ipv6, .icmpv6(.target))
            }
            if type == 137 {
                try reader.address(.ipv6, .icmpv6(.destination))
            }
        }
        try readNeighborOptions(&reader)
    }

    /// The options: a type, a length that counts the whole option in units of eight bytes and is never zero, then data
    /// (RFC 4861 §4.6).
    private mutating func readNeighborOptions(_ reader: inout FieldReader) throws(LayerStop) {
        // The options have no length of their own: they end where the message does.
        try reader.options(
            until: reader.rest.wireEnd,
            .icmpv6(.option),
            notRead: .icmpv6(.optionsNotRead),
            budget: &optionsLeft
        ) { reader throws(LayerStop) in
            let type = try reader.number(1, .icmpv6(.optionType))
            let length = try reader.size(1, .icmpv6(.optionLength), unit: 8)
            try reader.requireOption(length - 2)
            switch (type, length) {
            // An address of a link whose addresses have six bytes; another link's is left as bytes.
            case (1, 8), (2, 8):
                try reader.hardwareAddress(.icmpv6(.hardwareAddress))
            case (3, 32):
                try Self.readPrefix(&reader)
            case (5, 8):
                try reader.number(2, .icmpv6(.reserved))
                try reader.number(4, .icmpv6(.mtu))
            case (3, _), (5, _):
                throw .malformed(.optionLength)
            default:
                try reader.bytes(length - 2, .icmpv6(.optionData))
            }
            return true
        }
    }

    /// A Prefix Information option after its length (RFC 4861 §4.6.2).
    private static func readPrefix(_ reader: inout FieldReader) throws(LayerStop) {
        try reader.number(1, .icmpv6(.prefixLength))
        let flags = try reader.word(1)
        reader.flag(flags, 0, .icmpv6(.isOnLink))
        reader.flag(flags, 1, .icmpv6(.isAutonomous))
        reader.number(flags, 2 ..< 8, .icmpv6(.reserved))
        try reader.number(4, .icmpv6(.validLifetime))
        try reader.number(4, .icmpv6(.preferredLifetime))
        try reader.number(4, .icmpv6(.reserved))
        try reader.address(.ipv6, .icmpv6(.prefix))
    }
}
