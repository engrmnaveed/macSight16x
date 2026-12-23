// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The two ends of a packet, as its row may show them: what the Source and Destination columns show, and what a filter
/// reads. Both must take them from here, or a filter would answer about something the row does not show.
///
/// They are the ends of the innermost IP packet. One around it only takes it part of the way, and one that an ICMP
/// error quotes is another packet. When a header says that a packet is inside it and that one was not read, the ends
/// are not known.
///
/// A packet's bytes always hold where it went, so a packet joined to a connection shows no more of that than its
/// connection does: an address only when the connection's is known, and a port only when that is. A browser's
/// connection keeps neither (`FilterDestination.notKept`). Both ends are held back, since either may be the far one.
public struct PacketEnds: Sendable, Hashable {
    /// One end of a packet.
    public struct End: Sendable, Hashable {
        /// Its address, or `nil` when the packet carries no IP and so has none.
        public let address: Observed<InternetAddress?>
        /// Its port, or `nil` when the packet's protocol has none.
        public let port: Observed<UInt16?>
    }

    /// The end that sent it.
    public let source: End

    /// The end it is for.
    public let destination: End

    /// The ends of a packet joined to this connection, or to none (`FilterPacket.init`).
    public init(of tree: LayerTree, joinedTo connection: FilterConnection?) {
        let path = tree.path
        let addresses = Self.addresses(path)
        let ports = Self.ports(path)
        func end(_ address: Observed<InternetAddress?>, _ port: Observed<UInt16?>) -> End {
            guard let connection else { return End(address: address, port: port) }
            return End(
                address: Self.shown(address, with: connection.farAddress),
                port: Self.shown(port, with: connection.farPort)
            )
        }
        source = end(addresses.source, ports.source)
        destination = end(addresses.destination, ports.destination)
    }

    /// The packet's fact when the connection has its own, else not known for the connection's reason.
    private static func shown<Fact>(_ fact: Observed<Fact>, with connections: Observed<some Any>) -> Observed<Fact> {
        guard case let .unknown(reason) = connections else { return fact }
        return .unknown(reason)
    }

    private static func addresses(
        _ path: [Layer]
    ) -> (source: Observed<InternetAddress?>, destination: Observed<InternetAddress?>) {
        guard let packet = path.last(where: { $0.kind == .ipv4 || $0.kind == .ipv6 }) else {
            let none = none(if: path.contains { $0.kind == .arp }, InternetAddress.self)
            return (none, none)
        }
        guard !packet.mayHoldAnother else { return (.unknown(.notReported), .unknown(.notReported)) }
        return packet.kind == .ipv4
            ? (packet.address(.ipv4(.source)), packet.address(.ipv4(.destination)))
            : (packet.address(.ipv6(.source)), packet.address(.ipv6(.destination)))
    }

    private static func ports(
        _ path: [Layer]
    ) -> (source: Observed<UInt16?>, destination: Observed<UInt16?>) {
        if let segment = path.first(where: { $0.kind == .tcp }) {
            return (segment.port(.tcp(.sourcePort)), segment.port(.tcp(.destinationPort)))
        }
        if let datagram = path.first(where: { $0.kind == .udp }) {
            return (datagram.port(.udp(.sourcePort)), datagram.port(.udp(.destinationPort)))
        }
        // Another protocol may have ports of its own, and a later fragment's are in another packet.
        let none = none(if: path.contains { [.icmp, .icmpv6, .arp].contains($0.kind) }, UInt16.self)
        return (none, none)
    }

    private static func none<Fact>(if isNone: Bool, _: Fact.Type) -> Observed<Fact?> {
        isNone ? .known(nil) : .unknown(.notReported)
    }
}

private extension Layer {
    /// What an IP header says it holds when that is another IP packet (the IANA registry "Protocol Numbers").
    private static let packets: Set<UInt64> = [4, 41]
    /// And when it is an extension header of IPv6, which says in its turn what comes after it.
    private static let extensions: Set<UInt64> = [0, 43, 44, 51, 60]

    /// Whether the last IP packet on a path may hold another one that decoding did not come to: its headers say so, or
    /// they end before they say what it holds. Its ends are then not the innermost ones.
    var mayHoldAnother: Bool {
        guard let held = lastField(kind == .ipv4 ? .ipv4(.protocol) : .ipv6(.nextHeader), in: fields)?.value.written
        else { return true }
        return Self.packets.contains(held) || (kind == .ipv6 && Self.extensions.contains(held))
    }

    /// The last field of this name, among the fields and their parts.
    private func lastField(_ name: LayerFieldName, in fields: [LayerField]) -> LayerField? {
        for field in fields.reversed() {
            if field.name == name {
                return field
            }
            if let found = lastField(name, in: field.parts) {
                return found
            }
        }
        return nil
    }

    /// The address in a field, or not known when decoding did not come to the field.
    func address(_ name: LayerFieldName) -> Observed<InternetAddress?> {
        guard case let .address(address)? = field(name)?.value else { return .unknown(.notReported) }
        return .known(address)
    }

    /// The port in a field, or not known when decoding did not come to the field.
    func port(_ name: LayerFieldName) -> Observed<UInt16?> {
        guard let number = field(name)?.value.written, let port = UInt16(exactly: number) else {
            return .unknown(.notReported)
        }
        return .known(port)
    }
}

extension PacketEnds: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What it is, and never what it holds: where a packet went is private in every log.
    public var description: String {
        "<packet ends>"
    }

    /// What it is, and never what it holds.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping one does not print its values.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}

extension PacketEnds.End: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What it is, and never what it holds.
    public var description: String {
        "<packet end>"
    }

    /// What it is, and never what it holds.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping one does not print its values.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
