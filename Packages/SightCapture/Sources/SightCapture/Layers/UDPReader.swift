// SPDX-License-Identifier: Apache-2.0

/// UDP, from RFC 768, with a length of zero in an IPv6 packet as RFC 2675 §4 gives it a meaning.
///
/// The datagram ends where its length says. Bytes the IP packet has after that are the IP layer's trailer. What the
/// datagram carries is left as bytes: the protocols inside UDP are later work.
extension LayerDecoder {
    /// Reads a datagram that a layer of kind `outer` carries.
    mutating func readUDP(_ reader: inout FieldReader, inside outer: LayerKind?) throws(LayerStop) -> CarriedBytes? {
        try reader.number(2, .udp(.sourcePort))
        try reader.number(2, .udp(.destinationPort))
        let length = try reader.size(2, .udp(.length))
        try reader.number(2, .udp(.checksum))
        // A datagram in a jumbo payload may be longer than two bytes can say. Its length is then zero, and it ends
        // where the packet does. A sender may use zero for nothing else, but a receiver takes it the same way in any
        // IPv6 packet, so it is no fault there. In IPv4 it is: a length counts the eight bytes of the header.
        if length > 0 || outer != .ipv6 {
            try reader.setLength(length)
        }
        return .data(reader.rest)
    }
}
