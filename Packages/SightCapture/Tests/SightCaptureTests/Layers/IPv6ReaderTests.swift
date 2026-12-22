// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// IPv6 headers, their extension headers and what they carry.
@Suite("Layers: IPv6")
struct IPv6ReaderTests {
    typealias Case = PacketCase

    static let udp = Packet.udp([1, 2, 3, 4])

    @Test func `every kind of extension header decodes to its fields`() {
        let options = Packet.optionsHeader(next: 60, hex("05020000"))
            + Packet.optionsHeader(next: 43, hex("010400000000"))
        let others = hex("2c 00 04 01 0a0b0c0d") + Packet.fragmentHeader(next: 51, offset: 0, hasMore: true)
            + hex("11 04 0000 00000001 00000002 0a0b0c0d 0e0f1011 12131415")
        let tree = decode(Packet.ipv6(0, options + others + Packet.udp()), .ipv6)
        #expect(tree.outline == Self.everyHeader)
    }

    static let everyHeader = """
    ipv6 0..<104
      - version 0..<1 bits 0..<4 = 6
      - differentiatedServices 0..<2 bits 4..<10 = 0
      - congestion 1..<2 bits 2..<4 = 0
      - flowLabel 1..<4 bits 4..<24 = 0
      - payloadLength 4..<6 = 64 bytes (64)
      - nextHeader 6..<7 = 0
      - hopLimit 7..<8 = 64
      - source 8..<24 = 2001:db8::a
      - destination 24..<40 = 2001:db8:0:1::14
      - hopByHopOptions 40..<48
        - nextHeader 40..<41 = 60
        - headerLength 41..<42 = 8 bytes (0)
        - option 42..<46
          - optionType 42..<43 = 5
          - optionLength 43..<44 = 2 bytes (2)
          - optionData 44..<46 = bytes
        - option 46..<47
          - optionType 46..<47 = 0
        - option 47..<48
          - optionType 47..<48 = 0
      - destinationOptions 48..<56
        - nextHeader 48..<49 = 43
        - headerLength 49..<50 = 8 bytes (0)
        - option 50..<56
          - optionType 50..<51 = 1
          - optionLength 51..<52 = 4 bytes (4)
          - optionData 52..<56 = bytes
      - routing 56..<64
        - nextHeader 56..<57 = 44
        - headerLength 57..<58 = 8 bytes (0)
        - routingType 58..<59 = 4
        - segmentsLeft 59..<60 = 1
        - routingData 60..<64 = bytes
      - fragment 64..<72
        - nextHeader 64..<65 = 51
        - reserved 65..<66 = 0
        - fragmentOffset 66..<68 bits 0..<13 = 0 bytes (0)
        - reserved 67..<68 bits 5..<7 = 0
        - moreFragments 67..<68 bits 7..<8 = yes
        - identification 68..<72 = 16909060
      - authentication 72..<96
        - nextHeader 72..<73 = 17
        - headerLength 73..<74 = 24 bytes (4)
        - reserved 74..<76 = 0
        - securityParameters 76..<80 = 1
        - sequence 80..<84 = 2
        - checkValue 84..<96 = bytes
      udp 96..<104
        - sourcePort 96..<98 = 49153
        - destinationPort 98..<100 = 53
        - length 100..<102 = 8 bytes (8)
        - checksum 102..<104 = 51966
    """

    static let lengths: [Case] = [
        Case("another version", Packet.ipv6(17, udp, version: 4), "ipv6 (malformed version)"),
        Case("a payload one past the packet", Packet.ipv6(17, udp, payloadLength: 13), "ipv6 (malformed length)"),
        Case(
            "a payload of nothing, with UDP named",
            Packet.ipv6(17, udp, payloadLength: 0),
            "ipv6, udp (malformed endsInside), data (noDecoder)"
        ),
        Case(
            "a packet that ends inside its header",
            Array(Packet.ipv6(17, udp).prefix(39)),
            "ipv6 (malformed endsInside)"
        ),
    ]

    static let headers: [Case] = [
        Case(
            "hop-by-hop options after another header",
            Packet.ipv6(60, Packet.optionsHeader(next: 0) + Packet.optionsHeader(next: 17) + udp),
            "ipv6 (malformed hopByHopNotFirst)"
        ),
        Case(
            "an options header longer than the packet",
            Packet.ipv6(60, Packet.optionsHeader(next: 17, length: 2) + udp),
            "ipv6 (malformed headerLength)"
        ),
        Case(
            "a routing header longer than the packet",
            Packet.ipv6(43, hex("11 01 00 00 00000000")),
            "ipv6 (malformed headerLength)"
        ),
        Case("a routing header of the packet's rest", Packet.ipv6(43, hex("3b 00 00 00 00000000")), "ipv6"),
        Case(
            "an authentication header under its fixed fields",
            Packet.ipv6(51, hex("11 00 0000 00000001 00000002") + udp),
            "ipv6 (malformed headerLength)"
        ),
        Case(
            "an authentication header with no check value",
            Packet.ipv6(51, hex("11 01 0000 00000001 00000002") + udp),
            "ipv6, udp, data (noDecoder)"
        ),
        Case("a fragment header that ends early", Packet.ipv6(44, hex("11 00 0000")), "ipv6 (malformed endsInside)"),
        Case(
            "an option one past its header",
            Packet.ipv6(60, hex("11 00 05 05 00000000") + udp),
            "ipv6 (malformed optionLength)"
        ),
        Case(
            "an option to its header's end",
            Packet.ipv6(60, hex("11 00 05 04 00000000") + udp),
            "ipv6, udp, data (noDecoder)"
        ),
        Case(
            "an option with no room for its length",
            Packet.ipv6(60, hex("11 00 01 03 000000 05") + udp),
            "ipv6 (malformed endsInside)"
        ),
    ]

    static let carried: [Case] = [
        Case("TCP", Packet.ipv6(6, Packet.tcp()), "ipv6, tcp"),
        Case("IPv4 in IPv6", Packet.ipv6(4, Packet.ipv4(17, udp)), "ipv6, ipv4, udp, data (noDecoder)"),
        Case("IPv6 in IPv6", Packet.ipv6(41, Packet.ipv6(17, udp)), "ipv6, ipv6, udp, data (noDecoder)"),
        Case("ICMP for IPv4, which IPv6 does not carry", Packet.ipv6(1, udp), "ipv6, data (noDecoder)"),
        Case("an encrypted payload", Packet.ipv6(50, udp), "ipv6, data (securityPayload)"),
        Case("a mobility header, which carries nothing after it", Packet.ipv6(135, udp), "ipv6, data (noDecoder)"),
        Case("nothing, whatever is left", Packet.ipv6(59, udp), "ipv6"),
        Case(
            "a later fragment",
            Packet.ipv6(44, Packet.fragmentHeader(next: 17, offset: 1, hasMore: true) + udp),
            "ipv6, data (laterFragment)"
        ),
        Case(
            "a later fragment, whose next header is of the first and not read",
            Packet.ipv6(44, Packet.fragmentHeader(next: 60, offset: 1, hasMore: false) + udp),
            "ipv6, data (laterFragment)"
        ),
        Case(
            "a fragment that is the whole packet",
            Packet.ipv6(44, Packet.fragmentHeader(next: 17, offset: 0, hasMore: false) + udp),
            "ipv6, udp, data (noDecoder)"
        ),
        Case(
            "a first fragment that ends inside its headers",
            Packet.ipv6(44, Packet.fragmentHeader(next: 60, offset: 0, hasMore: true) + [17, 1, 1, 4]),
            "ipv6 (cut short)"
        ),
    ]

    @Test(arguments: lengths + headers + carried)
    func `a packet is held to its lengths, and its headers say what it carries`(_ test: Case) {
        let tree = decode(test.packet, .ipv6)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `what follows no next header is the packet's trailer`() {
        #expect(decode(Packet.ipv6(59, [1, 2]), .ipv6).outline.hasSuffix("  - trailer 40..<42 = bytes"))
    }

    // MARK: Jumbo payloads

    /// A jumbo payload option (RFC 2675 §2), which begins at a multiple of four bytes and two.
    static func jumbo(_ length: Int) -> [UInt8] {
        hex("c204") + Packet.u32(length)
    }

    @Test func `a jumbo payload ends where its option says, and its datagram where it does`() throws {
        let data = [UInt8](repeating: 3, count: 70000)
        let payload = Packet.optionsHeader(next: 17, Self.jumbo(70016)) + Packet.udp(data, length: 0)
        let tree = decode(Packet.ipv6(0, payload, payloadLength: 0) + [9, 9], .ipv6)
        #expect(tree.summary == "ipv6, udp, data (noDecoder), data (noDecoder)")
        #expect(tree.layers.map(\.range) == [0 ..< 70056, 70056 ..< 70058])
        let ipv6 = try #require(tree.layer(.ipv6))
        #expect(ipv6.field(.ipv6(.jumboLength))?.value == .size(bytes: 70016, written: 70016))
        #expect(tree.layer(.udp)?.range == 48 ..< 70056)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a jumbo payload that was not kept whole is cut and not malformed`() {
        let payload = Packet.optionsHeader(next: 17, Self.jumbo(70016)) + Packet.udp([1], length: 0)
        let tree = decode(Packet.ipv6(0, payload, payloadLength: 0), .ipv6, originalLength: 70056)
        #expect(tree.summary == "ipv6, udp, data (noDecoder)")
        #expect(tree.everyLayer.map(\.missingBytes) == [.known(69999), .known(69999), .known(69999)])
    }

    /// A packet whose option gives this length and that has as many bytes.
    static func whole(jumbo length: Int) -> [UInt8] {
        let data = [UInt8](repeating: 3, count: length - 8)
        return Packet.ipv6(0, Packet.optionsHeader(next: 253, jumbo(length)) + data, payloadLength: 0)
    }

    static let jumbos: [Case] = [
        Case("the greatest length the header could have said", whole(jumbo: 65535), "ipv6 (malformed length)"),
        Case("the least it could not", whole(jumbo: 65536), "ipv6, data (noDecoder)"),
        Case(
            "a length past the packet",
            Packet.ipv6(0, Packet.optionsHeader(next: 17, jumbo(65536)) + udp, payloadLength: 0),
            "ipv6 (malformed length)"
        ),
        Case(
            "both lengths",
            Packet.ipv6(0, Packet.optionsHeader(next: 17, jumbo(65536)) + udp),
            "ipv6 (malformed length)"
        ),
        Case(
            "neither length",
            Packet.ipv6(0, Packet.optionsHeader(next: 17) + udp, payloadLength: 0),
            "ipv6 (malformed length)"
        ),
        Case(
            "an option of another length",
            Packet.ipv6(0, Packet.optionsHeader(next: 17, hex("c203 000001")) + udp, payloadLength: 0),
            "ipv6 (malformed optionLength)"
        ),
    ]

    @Test(arguments: jumbos)
    func `a jumbo payload's option and a payload length of zero go together`(_ test: Case) {
        let tree = decode(test.packet, .ipv6)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }
}
