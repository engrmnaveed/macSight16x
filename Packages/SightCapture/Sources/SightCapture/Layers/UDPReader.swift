// SPDX-License-Identifier: Apache-2.0

/// UDP, from RFC 768, with a length of zero in an IPv6 packet as RFC 2675 §4 gives it a meaning.
///
/// The datagram ends where its length says. Bytes the IP packet has after that are the IP layer's trailer. A datagram
/// to a DHCP server's or a client's port carries a DHCP message (RFC 2131 §4.1). What any other carries is left as
/// bytes: DNS is later work.
extension LayerDecoder {
    /// The ports DHCP messages are sent to: 67 for a server or a relay agent, 68 for a client.
    private static let dhcpPorts: ClosedRange<UInt64> = 67 ... 68

    /// Reads a datagram that a layer of kind `outer` carries.
    mutating func readUDP(_ reader: inout FieldReader, inside outer: LayerKind?) throws(LayerStop) -> CarriedBytes? {
        try reader.number(2, .udp(.sourcePort))
        let port = try reader.number(2, .udp(.destinationPort))
        let length = try reader.size(2, .udp(.length))
        try reader.number(2, .udp(.checksum))
        // A datagram in a jumbo payload may be longer than two bytes can say. Its length is then zero, and it ends
        // where the packet does. A sender may use zero for nothing else, but a receiver takes it the same way in any
        // IPv6 packet, so it is no fault there. In IPv4 it is: a length counts the eight bytes of the header.
        if length > 0 || outer != .ipv6 {
            try reader.setLength(length)
        }
        let rest = reader.rest
        guard Self.dhcpPorts.contains(port), rest.wireEnd != rest.start else { return .data(rest) }
        return CarriedBytes(next: .kind(.dhcp), stretch: rest)
    }
}
