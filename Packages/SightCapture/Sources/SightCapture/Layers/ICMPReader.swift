// SPDX-License-Identifier: Apache-2.0

/// ICMP for IPv4, from RFC 792, with the next network's packet size from RFC 1191 §4 and the length of the quoted
/// packet from RFC 4884 §4.1 to §4.3.
///
/// An error quotes the start of the packet it is about, which is decoded as a packet of its own (`Layer.isQuoted`).
/// Bytes after the quoted packet, such as the extensions of RFC 4884, are the layer's trailer. A message of any other
/// type is left as bytes after its first four.
extension LayerDecoder {
    mutating func readICMP(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        let type = try reader.number(1, .icmp(.type))
        let code = try reader.number(1, .icmp(.code))
        try reader.number(2, .icmp(.checksum))
        var quotedLength = 0
        switch type {
        case 0, 8:
            try reader.number(2, .icmp(.identifier))
            try reader.number(2, .icmp(.sequence))
            return .data(reader.rest)
        case 13, 14:
            try reader.number(2, .icmp(.identifier))
            try reader.number(2, .icmp(.sequence))
            try reader.number(4, .icmp(.originateTimestamp))
            try reader.number(4, .icmp(.receiveTimestamp))
            try reader.number(4, .icmp(.transmitTimestamp))
            return nil
        case 3:
            try reader.number(1, .icmp(.unused))
            quotedLength = try reader.size(1, .icmp(.quotedLength), unit: 4)
            // Code 4: the packet was too large and must not be split.
            try reader.number(2, .icmp(code == 4 ? .nextHopMTU : .unused))
        case 4:
            try reader.number(4, .icmp(.unused))
        case 5:
            try reader.address(.ipv4, .icmp(.gateway))
        case 11:
            try reader.number(1, .icmp(.unused))
            quotedLength = try reader.size(1, .icmp(.quotedLength), unit: 4)
            try reader.number(2, .icmp(.unused))
        case 12:
            try reader.number(1, .icmp(.pointer))
            quotedLength = try reader.size(1, .icmp(.quotedLength), unit: 4)
            try reader.number(2, .icmp(.unused))
        default:
            return .data(reader.rest)
        }
        return try Self.quoted(.ipv4, reader, length: quotedLength)
    }

    /// The packet an ICMP error quotes: the bytes left in the message, or as many of them as it says are the packet's
    /// when `length` is not zero. Nothing says how much of the packet was left out, until the packet itself does.
    static func quoted(
        _ kind: LayerKind,
        _ reader: FieldReader,
        length: Int
    ) throws(LayerStop) -> CarriedBytes? {
        var stretch = reader.rest
        if length > 0 {
            let end = stretch.start + length
            guard end <= stretch.wireEnd ?? .max else { throw .malformed(.length) }
            stretch.end = min(stretch.end, end)
        }
        stretch.wireEnd = nil
        guard stretch.start < stretch.end else { return nil }
        return CarriedBytes(next: .kind(kind), stretch: stretch, isQuoted: true)
    }
}
