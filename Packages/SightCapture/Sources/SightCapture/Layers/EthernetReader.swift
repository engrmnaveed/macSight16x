// SPDX-License-Identifier: Apache-2.0

/// Ethernet, from RFC 894 (IPv4 over Ethernet), RFC 2464 §3 (IPv6 over Ethernet) and RFC 9542 §3 (types and lengths):
/// two addresses of six bytes, then two bytes that are a length up to 1,500 or a type from 0x0600. A VLAN tag is IEEE
/// 802.1Q's, laid out in RFC 7178 §2.1: a type, then three bits of priority, one that says the frame may be dropped
/// first and twelve that name the VLAN. That RFC keeps to one tag, of the type 0x8100, and calls other types and
/// stacked tags an extension of it; the type 0x88A8, a provider's, is from the registry below.
extension LayerDecoder {
    /// The types that say what a frame carries (the IANA registry "IEEE 802 Numbers").
    private enum FrameType {
        static let ipv4: UInt64 = 0x0800
        static let arp: UInt64 = 0x0806
        static let customerTag: UInt64 = 0x8100
        static let ipv6: UInt64 = 0x86DD
        static let serviceTag: UInt64 = 0x88A8
        /// The least a type can be.
        static let least: UInt64 = 0x0600
        /// The most a length can be.
        static let greatestLength: UInt64 = 1500
    }

    mutating func readEthernet(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        try reader.hardwareAddress(.ethernet(.destination))
        try reader.hardwareAddress(.ethernet(.source))
        var type = try reader.peekUInt16()
        var tags = 0
        while type == FrameType.customerTag || type == FrameType.serviceTag {
            guard tags < LayerLimits.vlanTags else { return .data(reader.rest, .limit) }
            tags += 1
            try reader.group(.ethernet(.tag)) { reader throws(LayerStop) in
                try reader.number(2, .ethernet(.tagType))
                let tag = try reader.word(2)
                reader.number(tag, 0 ..< 3, .ethernet(.tagPriority))
                reader.flag(tag, 3, .ethernet(.tagDropEligible))
                reader.number(tag, 4 ..< 16, .ethernet(.tagVLAN))
            }
            type = try reader.peekUInt16()
        }
        if type <= FrameType.greatestLength {
            // The rest is an IEEE 802.2 frame, which no decoder here reads.
            let length = try reader.size(2, .ethernet(.length))
            let end = reader.offset + length
            guard end <= reader.layer.wireEnd ?? .max else { throw .malformed(.length) }
            let carried = Stretch(start: reader.offset, end: min(end, reader.layer.end), wireEnd: end)
            return .data(carried)
        }
        try reader.number(2, .ethernet(.type))
        guard type >= FrameType.least else { throw .malformed(.typeOrLength) }
        switch type {
        case FrameType.ipv4: return CarriedBytes(next: .kind(.ipv4), stretch: reader.rest)
        case FrameType.ipv6: return CarriedBytes(next: .kind(.ipv6), stretch: reader.rest)
        case FrameType.arp: return CarriedBytes(next: .kind(.arp), stretch: reader.rest)
        default: return .data(reader.rest)
        }
    }
}
