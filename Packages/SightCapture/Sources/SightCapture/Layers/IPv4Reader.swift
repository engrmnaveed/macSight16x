// SPDX-License-Identifier: Apache-2.0

/// IPv4, from RFC 791 §3.1, with the second byte as RFC 2474 §3 and RFC 3168 §5 split it.
///
/// The fixed fields are read before the lengths are judged, so a packet with a wrong length still says who sent it to
/// whom. Fragments are not put together: the first is decoded as far as it goes, and a later one is left as bytes.
extension LayerDecoder {
    /// The options that are one byte with no length: the end of the list and no operation.
    private static let endOfOptions: UInt64 = 0
    private static let noOperation: UInt64 = 1

    mutating func readIPv4(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        let start = reader.offset
        let first = try reader.word(1)
        let version = reader.number(first, 0 ..< 4, .ipv4(.version))
        let headerLength = reader.size(first, 4 ..< 8, .ipv4(.headerLength), unit: 4)
        guard version == 4 else { throw .malformed(.version) }
        let service = try reader.word(1)
        reader.number(service, 0 ..< 6, .ipv4(.differentiatedServices))
        reader.number(service, 6 ..< 8, .ipv4(.congestion))
        let totalLength = try reader.size(2, .ipv4(.totalLength))
        try reader.number(2, .ipv4(.identification))
        let fragment = try reader.word(2)
        reader.flags(
            fragment,
            from: 0,
            .ipv4(.flags),
            [.ipv4(.reservedFlag), .ipv4(.dontFragment), .ipv4(.moreFragments)]
        )
        let fragmentOffset = reader.size(fragment, 3 ..< 16, .ipv4(.fragmentOffset), unit: 8)
        try reader.number(1, .ipv4(.timeToLive))
        let carried = try reader.number(1, .ipv4(.protocol))
        try reader.number(2, .ipv4(.checksum))
        try reader.address(.ipv4, .ipv4(.source))
        try reader.address(.ipv4, .ipv4(.destination))

        // Either length is refused when it ends inside the fields just read.
        try reader.setLength(totalLength)
        let headerEnd = try reader.headerEnd(headerLength, from: start)
        if headerEnd > reader.offset {
            try reader.group(.ipv4(.options)) { reader throws(LayerStop) in
                try readIPv4Options(&reader, until: headerEnd)
            }
        }
        if fragmentOffset > 0 {
            return .data(reader.rest, .laterFragment)
        }
        if fragment.value & 0x2000 != 0 {
            reader.openEnd()
        }
        return Self.carried(by: carried, inside: .ipv4, reader.rest)
    }

    /// The options: a type of one byte, then for all but two of them a length that counts both bytes, then data.
    private mutating func readIPv4Options(_ reader: inout FieldReader, until end: Int) throws(LayerStop) {
        try reader.options(
            until: end,
            .ipv4(.option),
            notRead: .ipv4(.optionsNotRead),
            budget: &optionsLeft
        ) { reader throws(LayerStop) in
            let type = try reader.number(1, .ipv4(.optionType))
            if type == Self.endOfOptions {
                return false
            }
            if type == Self.noOperation {
                return true
            }
            let length = try reader.size(1, .ipv4(.optionLength))
            try reader.requireOption(length - 2)
            try reader.bytes(length - 2, .ipv4(.optionData))
            return true
        }
        try reader.bytes(end - reader.offset, .ipv4(.optionPadding))
    }

    /// What an IP header's protocol number says follows (the IANA registry "Protocol Numbers"). `nil` when nothing here
    /// does and the protocol is one no decoder reads.
    static func carried(by number: UInt64, inside version: LayerKind, _ rest: Stretch) -> CarriedBytes? {
        let kind: LayerKind
        switch (number, version) {
        case (1, .ipv4): kind = .icmp
        // A packet inside a packet: RFC 2003, RFC 2473 and RFC 4213.
        case (4, _): kind = .ipv4
        case (41, _): kind = .ipv6
        case (6, _): kind = .tcp
        case (17, _): kind = .udp
        case (58, .ipv6): kind = .icmpv6
        case (50, _): return .data(rest, .securityPayload)
        default: return .data(rest)
        }
        return CarriedBytes(next: .kind(kind), stretch: rest)
    }
}
