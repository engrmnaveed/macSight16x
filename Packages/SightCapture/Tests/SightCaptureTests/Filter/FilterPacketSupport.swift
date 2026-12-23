// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a filter's text says of a decoded packet.
func answer(_ text: String, _ packet: FilterPacket) throws(FilterError) -> FilterAnswer {
    try FilterEvaluator(Filter(parsing: text, for: .packets)).answer(for: packet)
}

extension FilterPacket {
    /// What a filter reads of these bytes: an Ethernet frame sent by this Mac and joined to no connection, unless the
    /// test says otherwise.
    init(
        decoding bytes: [UInt8],
        _ linkType: PcapngLinkType = .ethernet,
        originalLength: Int? = nil,
        direction: PcapngPacketFlags.Direction = .outbound,
        joinedTo connection: FilterConnection? = nil
    ) {
        self.init(
            decode(bytes, linkType, originalLength: originalLength), direction: direction, connection: connection
        )
    }
}

/// `Packet`'s packets, each in an Ethernet frame.
enum Framed {
    /// A frame with an IPv4 packet. `fragment` is the two bytes of flags and offset.
    static func ipv4(
        _ number: UInt8,
        _ payload: [UInt8],
        fragment: Int = 0,
        totalLength: Int? = nil,
        version: Int = 4
    ) -> [UInt8] {
        Packet.ethernet(0x0800, Packet.ipv4(
            number, payload, fragment: fragment, totalLength: totalLength, version: version
        ))
    }

    /// A frame with an IPv6 packet. `next` is the first next header.
    static func ipv6(_ next: UInt8, _ payload: [UInt8]) -> [UInt8] {
        Packet.ethernet(0x86DD, Packet.ipv6(next, payload))
    }
}

extension Endpoint {
    /// This Mac's end of the packets below.
    static let here = Endpoint(address: .ipv4(192, 0, 2, 10), port: 50123)
    /// The other end of the packets below.
    static let there = Endpoint(address: .ipv4(203, 0, 113, 7), port: 443)
}

/// Builds packets between two ends of the test's choosing, where `Packet`'s are always the same two.
enum Between {
    /// Which part of a datagram a packet holds.
    enum Part: CaseIterable {
        case whole, first, later
    }

    /// An Ethernet frame with an IP packet of the family both addresses have.
    static func frame(
        _ number: UInt8,
        _ source: InternetAddress,
        _ destination: InternetAddress,
        _ payload: [UInt8],
        part: Part = .whole
    ) -> [UInt8] {
        Packet.ethernet(
            source.family == .ipv4 ? 0x0800 : 0x86DD, packet(number, source, destination, payload, part: part)
        )
    }

    static func packet(
        _ number: UInt8,
        _ source: InternetAddress,
        _ destination: InternetAddress,
        _ payload: [UInt8],
        part: Part = .whole
    ) -> [UInt8] {
        precondition(source.family == destination.family, "an IP packet's addresses are of one family")
        let ends = source.octets + destination.octets
        guard source.family == .ipv6 else {
            let fragment = [Part.whole: 0, .first: 0x2000, .later: 185][part]!
            return hex("4500") + Packet.u16(20 + payload.count) + hex("1234") + Packet.u16(fragment)
                + [64, number] + hex("abcd") + ends + payload
        }
        let header = part == .whole ? []
            : Packet.fragmentHeader(next: number, offset: part == .first ? 0 : 185, hasMore: part == .first)
        return hex("60000000") + Packet.u16(header.count + payload.count) + [part == .whole ? number : 44, 64]
            + ends + header + payload
    }

    static func tcp(_ source: UInt16, _ destination: UInt16, _ payload: [UInt8] = []) -> [UInt8] {
        Packet.u16(Int(source)) + Packet.u16(Int(destination)) + hex("11223344 55667788 5018 1000 beef 0000") + payload
    }

    static func udp(_ source: UInt16, _ destination: UInt16, _ payload: [UInt8] = []) -> [UInt8] {
        Packet.u16(Int(source)) + Packet.u16(Int(destination)) + Packet.u16(8 + payload.count) + hex("cafe") + payload
    }

    /// A frame with a TCP segment from one end to the other.
    static func segment(_ source: Endpoint, _ destination: Endpoint, _ payload: [UInt8] = []) -> [UInt8] {
        frame(6, source.address, destination.address, tcp(source.port, destination.port, payload))
    }
}

extension SmallWorld {
    /// An end whose address is of this family.
    mutating func end(_ family: InternetAddress.Family) -> Endpoint {
        var address = Self.address(random.below(32))
        while address.family != family {
            address = Self.address(random.below(32))
        }
        return Endpoint(address: address, port: random.pick(Self.ports))
    }
}

/// The first bytes a program sends, with the name of where it goes in them.
enum NamedBytes: String, CaseIterable, Sendable {
    case tls, http

    func naming(_ host: String, secret: String = "0123456789") -> [UInt8] {
        switch self {
        case .tls: Self.clientHello(host)
        case .http:
            Array("GET /\(secret) HTTP/1.1\r\nHost: \(host)\r\nAuthorization: Bearer \(secret)\r\n\r\n".utf8)
        }
    }

    /// A TLS ClientHello that asks for one server's name (RFC 8446 §4.1.2, RFC 6066 §3).
    private static func clientHello(_ host: String) -> [UInt8] {
        let name = Array(host.utf8)
        let entry = [0] + Packet.u16(name.count) + name
        let list = Packet.u16(entry.count) + entry
        let extensions = hex("0000") + Packet.u16(list.count) + list
        let body = hex("0303") + [UInt8](repeating: 7, count: 32) + hex("00 0002 1301 01 00")
            + Packet.u16(extensions.count) + extensions
        let handshake = [1, 0] + Packet.u16(body.count) + body
        return hex("160301") + Packet.u16(handshake.count) + handshake
    }

    /// The name a reader finds in the bytes, so that a test knows it is there to be found.
    static func name(in bytes: [UInt8]) -> String? {
        if case let .clientHello(summary) = TLSClientHelloParser.parse(bytes.span) {
            return summary.serverName?.untrusted
        }
        return String(bytes: bytes, encoding: .utf8)?.firstMatch(of: /\r\nHost: ([^\r]*)\r\n/).map { String($0.1) }
    }
}
