// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// IPv4 headers: options, lengths, fragments and what they carry.
@Suite("Layers: IPv4")
struct IPv4ReaderTests {
    @Test func `the options are read one by one, and what follows the end of the list is padding`() throws {
        let options = hex("01 07 07 04 c0000201 01 00 ff ff")
        let tree = decode(Packet.ipv4(17, Packet.udp(), options: options), .ipv4)
        let ipv4 = try #require(tree.layer(.ipv4))
        #expect(ipv4.field(.ipv4(.headerLength))?.value == .size(bytes: 32, written: 8))
        let outline = tree.outline(.ipv4).split(separator: "\n").drop { !$0.contains("- options") }
        #expect(outline.prefix { !$0.contains("udp") }.joined(separator: "\n") == """
          - options 20..<32
            - option 20..<21
              - optionType 20..<21 = 1
            - option 21..<28
              - optionType 21..<22 = 7
              - optionLength 22..<23 = 7 bytes (7)
              - optionData 23..<28 = bytes
            - option 28..<29
              - optionType 28..<29 = 1
            - option 29..<30
              - optionType 29..<30 = 0
            - optionPadding 30..<32 = bytes
        """)
        #expect(tree.summary == "ipv4, udp")
    }

    typealias Case = PacketCase

    static let udp = Packet.udp([1, 2, 3, 4])

    static let lengths: [Case] = [
        Case("another version", Packet.ipv4(17, udp, version: 5), "ipv4 (malformed version)"),
        Case("a header of four words", Packet.ipv4(17, udp, headerWords: 4), "ipv4 (malformed headerLength)"),
        Case("a header of no words", Packet.ipv4(17, udp, headerWords: 0), "ipv4 (malformed headerLength)"),
        Case("a header longer than the packet", Packet.ipv4(17, udp, headerWords: 15), "ipv4 (malformed headerLength)"),
        Case("a total length of zero", Packet.ipv4(17, udp, totalLength: 0), "ipv4 (malformed length)"),
        Case("a total length inside the header", Packet.ipv4(17, udp, totalLength: 19), "ipv4 (malformed length)"),
        Case(
            "a total length inside the options",
            Packet.ipv4(17, udp, options: [1, 1, 1, 1], totalLength: 22),
            "ipv4 (malformed headerLength), data (noDecoder)"
        ),
        Case("a total length one past the packet", Packet.ipv4(17, udp, totalLength: 33), "ipv4 (malformed length)"),
        Case("the greatest total length", Packet.ipv4(17, udp, totalLength: 65535), "ipv4 (malformed length)"),
        Case("a header only", Packet.ipv4(253, []), "ipv4"),
        Case(
            "a packet that ends inside its header",
            Array(Packet.ipv4(17, udp).prefix(19)),
            "ipv4 (malformed endsInside)"
        ),
        Case("a UDP datagram of nothing", Packet.ipv4(17, []), "ipv4, udp (malformed endsInside)"),
    ]

    static let options: [Case] = [
        Case("an option of length 0", Packet.ipv4(17, udp, options: [7, 0, 0, 0]), "ipv4 (malformed optionLength)"),
        Case("an option of length 1", Packet.ipv4(17, udp, options: [7, 1, 0, 0]), "ipv4 (malformed optionLength)"),
        Case(
            "an option of its first two bytes",
            Packet.ipv4(17, udp, options: [7, 2, 1, 1]),
            "ipv4, udp, data (noDecoder)"
        ),
        Case(
            "an option to the header's end",
            Packet.ipv4(17, udp, options: [7, 4, 9, 9]),
            "ipv4, udp, data (noDecoder)"
        ),
        Case(
            "an option one past the header",
            Packet.ipv4(17, udp, options: [7, 5, 9, 9]),
            "ipv4 (malformed optionLength)"
        ),
        Case(
            "an option with no room for its length",
            Packet.ipv4(17, udp, options: [1, 1, 1, 7]),
            "ipv4 (malformed endsInside)"
        ),
    ]

    static let carried: [Case] = [
        Case("TCP", Packet.ipv4(6, Packet.tcp()), "ipv4, tcp"),
        Case("ICMP", Packet.ipv4(1, Packet.icmp(8, 0, hex("00010002"))), "ipv4, icmp"),
        Case("IPv4 in IPv4", Packet.ipv4(4, Packet.ipv4(17, udp)), "ipv4, ipv4, udp, data (noDecoder)"),
        Case("IPv6 in IPv4", Packet.ipv4(41, Packet.ipv6(17, udp)), "ipv4, ipv6, udp, data (noDecoder)"),
        Case("an encrypted payload", Packet.ipv4(50, udp), "ipv4, data (securityPayload)"),
        Case("ICMP for IPv6, which IPv4 does not carry", Packet.ipv4(58, udp), "ipv4, data (noDecoder)"),
        Case("a protocol for experiments", Packet.ipv4(253, udp), "ipv4, data (noDecoder)"),
        Case("a later fragment", Packet.ipv4(17, udp, fragment: 0x0001), "ipv4, data (laterFragment)"),
        Case(
            "a later fragment with more to come",
            Packet.ipv4(17, udp, fragment: 0x2001),
            "ipv4, data (laterFragment)"
        ),
        Case("a later fragment of nothing", Packet.ipv4(17, [], fragment: 0x0001), "ipv4"),
    ]

    @Test(arguments: lengths + options + carried)
    func `a packet is held to its lengths, and its protocol says what it carries`(_ test: Case) {
        let tree = decode(test.packet, .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a packet with a wrong length still says who sent it to whom, and its other bytes are kept`() {
        let tree = decode(Packet.ipv4(17, Self.udp, totalLength: 19), .ipv4)
        let lines = tree.outline(.ipv4).split(separator: "\n")
        #expect(lines.first == "ipv4 0..<32 malformed: length")
        #expect(lines.suffix(3) == [
            "  - source 12..<16 = 192.0.2.10",
            "  - destination 16..<20 = 198.51.100.20",
            "  - undecoded 20..<32 = bytes",
        ])
    }

    /// A first fragment of 16 bytes of a datagram that is longer: the datagram says so, and a segment cannot.
    @Test func `the first fragment is decoded as far as it goes`() {
        let datagram = Array(Packet.udp([UInt8](repeating: 5, count: 100)).prefix(16))
        let udp = decode(Packet.ipv4(17, datagram, fragment: 0x2000), .ipv4)
        #expect(udp.summary == "ipv4, udp, data (noDecoder)")
        #expect(udp.everyLayer.map(\.missingBytes) == [.known(0), .known(92), .known(92)])

        let segment = Array(Packet.tcp([UInt8](repeating: 5, count: 100)).prefix(16))
        let tcp = decode(Packet.ipv4(6, segment, fragment: 0x2000), .ipv4)
        #expect(tcp.summary == "ipv4, tcp (cut short)")
        #expect(tcp.everyLayer.map(\.missingBytes) == [.known(0), .unknown(.notReported)])
        for tree in [udp, tcp] {
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }

    @Test func `the fragment offset counts eight bytes, and the flags are the three bits before it`() throws {
        let tree = decode(Packet.ipv4(17, Self.udp, fragment: 0xBFFF), .ipv4)
        let ipv4 = try #require(tree.layer(.ipv4))
        #expect(ipv4.field(.ipv4(.fragmentOffset))?.value == .size(bytes: 65528, written: 8191))
        #expect(ipv4.field(.ipv4(.reservedFlag))?.value == .flag(true))
        #expect(ipv4.field(.ipv4(.dontFragment))?.value == .flag(false))
        #expect(ipv4.field(.ipv4(.moreFragments))?.value == .flag(true))
    }
}
