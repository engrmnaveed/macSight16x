// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Which protocols a packet has, which it is known not to have, and which it may have for all its bytes say.
struct FilterPacketProtocolTests {
    struct Row: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var bytes: [UInt8]
        var linkType: PcapngLinkType
        var originalLength: Int?
        var used: Set<FilterProtocol>
        /// Those that may be there or not. The rest are known not to be.
        var notKnown: Set<FilterProtocol>

        init(
            _ name: String,
            _ bytes: some Sequence<UInt8>,
            _ linkType: PcapngLinkType = .ethernet,
            originalLength: Int? = nil,
            used: Set<FilterProtocol>,
            notKnown: Set<FilterProtocol> = []
        ) {
            testDescription = name
            self.bytes = Array(bytes)
            self.linkType = linkType
            self.originalLength = originalLength
            self.used = used
            self.notKnown = notKnown
        }
    }

    private static let packet4 = Packet.ipv4(6, Packet.tcp())
    private static let frame4 = Packet.ethernet(0x0800, packet4)
    private static let datagram4 = Framed.ipv4(17, Packet.udp([1, 2, 3]))
    private static let arp = Packet.ethernet(0x0806, Packet.arp())
    private static let error4 = Packet.icmp(3, 3, [0, 0, 0, 0] + ICMPReaderTests.quoted4)
    private static let error6 = Packet.icmp(1, 4, [0, 0, 0, 0] + ICMPReaderTests.quoted6)

    private static let tcp4: Set<FilterProtocol> = [.ethernet, .ipv4, .tcp]
    private static let udp4: Set<FilterProtocol> = [.ethernet, .ipv4, .udp]
    private static let udp6: Set<FilterProtocol> = [.ethernet, .ipv6, .udp]
    private static let icmp4: Set<FilterProtocol> = [.ethernet, .ipv4, .icmp]
    private static let icmp6: Set<FilterProtocol> = [.ethernet, .ipv6, .icmpv6]
    private static let all = Set(FilterProtocol.allCases)
    /// What TCP may carry, and UDP, some of it alone.
    private static let overTCP: Set<FilterProtocol> = [.dns, .tls, .http]
    private static let overUDP: Set<FilterProtocol> = [.dns, .tls, .http, .mdns, .dhcp, .quic]

    static let whole: [Row] = [
        Row("a TCP segment with no data", frame4, used: tcp4),
        Row("the same, filled up to the least a frame holds", frame4 + [0, 0, 0, 0, 0, 0], used: tcp4),
        Row("an empty datagram", Framed.ipv6(17, Packet.udp()), used: udp6),
        Row("no frame around it", packet4, .raw, used: [.ipv4, .tcp]),
        Row("ARP", arp, used: [.ethernet, .arp]),
        Row("an ICMP error that quotes a datagram", Framed.ipv4(1, error4), used: icmp4),
        Row("an ICMPv6 error that quotes a datagram", Framed.ipv6(58, error6), used: icmp6),
        Row("IPv4 in IPv6", Framed.ipv6(4, packet4), used: [.ethernet, .ipv4, .ipv6, .tcp]),
    ]

    /// What follows the transport's header has no decoder, or is not all here.
    static let carrying: [Row] = [
        Row("a TCP segment with data", Framed.ipv4(6, Packet.tcp([1])), used: tcp4, notKnown: overTCP),
        Row("a datagram with data", Framed.ipv6(17, Packet.udp([1])), used: udp6, notKnown: overUDP),
        Row("an echo with data", Framed.ipv4(1, Packet.icmp(8, 0, [0, 1, 0, 2, 3])), used: icmp4, notKnown: overTCP),
        Row("data that was not kept", frame4, originalLength: frame4.count + 9, used: tcp4, notKnown: overTCP),
        Row("bytes after it not kept", packet4, .raw, originalLength: 60, used: [.ipv4, .tcp], notKnown: overTCP),
        Row(
            "a datagram's data not kept", datagram4.dropLast(3), originalLength: datagram4.count, used: udp4,
            notKnown: overUDP
        ),
        Row("a first fragment", Framed.ipv4(6, Packet.tcp(), fragment: 0x2000), used: tcp4, notKnown: overTCP),
        Row("a wrong TCP header length", Framed.ipv4(6, Packet.tcp(headerWords: 4)), used: tcp4, notKnown: overTCP),
        Row("no TCP header kept", frame4.prefix(34), originalLength: frame4.count, used: tcp4, notKnown: overTCP),
    ]

    /// Decoding did not come to a transport, so what is inside may be anything but ARP, which IP does not carry.
    static let closed = [
        ("a later fragment", Framed.ipv4(6, Packet.tcp(), fragment: 185)),
        ("a later fragment with no bytes", Framed.ipv4(6, [], fragment: 185)),
        ("an encrypted payload", Framed.ipv4(50, hex("01020304 05060708"))),
        ("a protocol with no decoder", Framed.ipv4(47, hex("00000800") + packet4)),
        ("a protocol with no decoder and no bytes", Framed.ipv4(132, [])),
        ("a packet of a wrong version", Framed.ipv4(6, Packet.tcp(), version: 5)),
        ("a packet of a wrong length", Framed.ipv4(6, Packet.tcp(), totalLength: 9000)),
    ].map { name, frame in
        Row(name, frame, used: [.ethernet, .ipv4], notKnown: all.subtracting([.ethernet, .ipv4, .arp]))
    }

    static let unread: [Row] = [
        Row(
            "a frame of another type", Packet.ethernet(0x8847, hex("00000140") + packet4), used: [.ethernet],
            notKnown: all.subtracting([.ethernet])
        ),
        Row(
            "a frame that ends in its header", frame4.prefix(6), originalLength: 60, used: [.ethernet],
            notKnown: all.subtracting([.ethernet])
        ),
        Row("a link type with no decoder", hex("02000000") + packet4, .null, used: [], notKnown: all),
        Row("neither version of IP", hex("50000000"), .raw, used: [], notKnown: all),
        Row("no bytes", [], used: [], notKnown: all),
        // Nothing runs over ARP, so a frame of it that is cut or broken holds nothing else either.
        Row("ARP that was not kept", arp.prefix(20), originalLength: arp.count, used: [.ethernet, .arp]),
    ]

    @Test(arguments: whole + carrying + closed + unread)
    func `a protocol is there, known not to be, or not known`(_ row: Row) {
        let packet = FilterPacket(decoding: row.bytes, row.linkType, originalLength: row.originalLength)
        for value in FilterProtocol.allCases {
            switch packet.uses(value) {
            case .known(true): #expect(row.used.contains(value), "\(value)")
            case .known(false): #expect(!row.used.contains(value) && !row.notKnown.contains(value), "\(value)")
            case .unknown: #expect(row.notKnown.contains(value), "\(value)")
            }
        }
    }

    @Test func `has asks what the protocols say`() throws {
        let ack = FilterPacket(decoding: Self.frame4)
        #expect(try answer("has:protocol protocol:tcp not protocol:tls", ack) == .yes)
        #expect(try answer("has:protocol", FilterPacket(decoding: [])) == .notKnown)
    }

    /// The joined connection has a fact of its own about TLS, and it is about the connection: many of its packets carry
    /// none.
    @Test func `a packet of a TLS connection carries TLS only when its own bytes say so`() throws {
        let joined = FilterPacket(decoding: Between.segment(.here, .there), joinedTo: SampleConnection.facts())
        #expect(try answer("protocol:tls", joined) == .no)
        let data = FilterPacket(decoding: Between.segment(.here, .there, [1]), joinedTo: SampleConnection.facts())
        #expect(try answer("protocol:tls", data) == .notKnown)
    }
}
