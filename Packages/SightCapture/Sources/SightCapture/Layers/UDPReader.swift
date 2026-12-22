// SPDX-License-Identifier: Apache-2.0

/// UDP, from RFC 768, with a length of zero as RFC 2675 §4 gives it a meaning.
///
/// The datagram ends where its length says. Bytes the IP packet has after that are the IP layer's trailer. What the
/// datagram carries is left as bytes: the protocols inside UDP are later work.
extension LayerDecoder {
    mutating func readUDP(_ reader: inout FieldReader) throws(LayerStop) -> CarriedBytes? {
        try reader.number(2, .udp(.sourcePort))
        try reader.number(2, .udp(.destinationPort))
        let length = try reader.size(2, .udp(.length))
        try reader.number(2, .udp(.checksum))
        // In a jumbo payload the datagram may be longer than two bytes can say. Its length is then 0, and it ends
        // where the packet does.
        let available = reader.layer.wireEnd.map { $0 - reader.layer.start }
        if length > 0 || available ?? 0 <= 65535 {
            try reader.setLength(length)
        }
        return .data(reader.rest)
    }
}
