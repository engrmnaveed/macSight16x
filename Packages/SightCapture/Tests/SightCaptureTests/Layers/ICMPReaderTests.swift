// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// ICMP messages for IPv4 and IPv6, and the packets they quote.
@Suite("Layers: ICMP")
struct ICMPReaderTests {
    typealias Case = PacketCase

    /// The start of a longer packet: its header and the first eight bytes after it.
    static let quoted4 = Packet.ipv4(17, Packet.udp(length: 1480), totalLength: 1500)
    static let quoted6 = Packet.ipv6(17, Packet.udp(length: 1460), payloadLength: 1460)

    static func icmp(_ message: [UInt8]) -> [UInt8] {
        Packet.ipv4(1, message)
    }

    static func icmpv6(_ message: [UInt8]) -> [UInt8] {
        Packet.ipv6(58, message)
    }

    @Test func `an error decodes the packet it quotes, which is cut and not malformed`() {
        let tree = decode(Self.icmp(Packet.icmp(3, 4, hex("0000 0578") + Self.quoted4)), .ipv4)
        #expect(tree.outline(.icmp) == """
        icmp 20..<56
          - type 20..<21 = 3
          - code 21..<22 = 4
          - checksum 22..<24 = 61453
          - unused 24..<25 = 0
          - quotedLength 25..<26 = 0 bytes (0)
          - nextHopMTU 26..<28 = 1400
          ipv4 28..<56 quoted, 1472 missing
            - version 28..<29 bits 0..<4 = 4
            - headerLength 28..<29 bits 4..<8 = 20 bytes (5)
            - differentiatedServices 29..<30 bits 0..<6 = 0
            - congestion 29..<30 bits 6..<8 = 0
            - totalLength 30..<32 = 1500 bytes (1500)
            - identification 32..<34 = 4660
            - flags 34..<35 bits 0..<3
              - reservedFlag 34..<35 bits 0..<1 = no
              - dontFragment 34..<35 bits 1..<2 = no
              - moreFragments 34..<35 bits 2..<3 = no
            - fragmentOffset 34..<36 bits 3..<16 = 0 bytes (0)
            - timeToLive 36..<37 = 64
            - protocol 37..<38 = 17
            - checksum 38..<40 = 43981
            - source 40..<44 = 192.0.2.10
            - destination 44..<48 = 198.51.100.20
            udp 48..<56, 1472 missing
              - sourcePort 48..<50 = 49153
              - destinationPort 50..<52 = 53
              - length 52..<54 = 1480 bytes (1480)
              - checksum 54..<56 = 51966
        """)
    }

    /// RFC 4884: the quoted packet filled up to 128 bytes with zeros, then an extension.
    @Test func `an error that states the quoted packet's length keeps what follows as its trailer`() throws {
        let filled = Self.quoted4 + [UInt8](repeating: 0, count: 100)
        let message = Packet.icmp(11, 0, hex("00 20 0000") + filled + hex("2000 0000 0008 0101 00010203"))
        let tree = decode(Self.icmp(message), .ipv4)
        let icmp = try #require(tree.layer(.icmp))
        #expect(icmp.field(.icmp(.quotedLength))?.value == .size(bytes: 128, written: 32))
        #expect(icmp.carried.map(\.range) == [28 ..< 156])
        #expect(icmp.fields.last?.name == .trailer)
        #expect(icmp.fields.last?.range == 156 ..< 168)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    static let messages: [Case] = [
        Case("an echo request", icmp(Packet.icmp(8, 0, hex("00010002 aabb"))), "ipv4, icmp, data (noDecoder)"),
        Case("an echo reply with no data", icmp(Packet.icmp(0, 0, hex("00010002"))), "ipv4, icmp"),
        Case(
            "a timestamp request",
            icmp(Packet.icmp(13, 0, hex("00010002 00000001 00000002 00000003"))),
            "ipv4, icmp"
        ),
        Case(
            "a timestamp reply that ends early",
            icmp(Packet.icmp(14, 0, hex("00010002 00000001 00000002 0000"))),
            "ipv4, icmp (malformed endsInside)"
        ),
        Case(
            "a source quench",
            icmp(Packet.icmp(4, 0, hex("00000000") + quoted4)),
            "ipv4, icmp, ipv4, udp"
        ),
        Case("a redirect", icmp(Packet.icmp(5, 1, hex("c0000201") + quoted4)), "ipv4, icmp, ipv4, udp"),
        Case(
            "a parameter problem",
            icmp(Packet.icmp(12, 0, hex("14 00 0000") + quoted4)),
            "ipv4, icmp, ipv4, udp"
        ),
        Case("an error that quotes nothing", icmp(Packet.icmp(3, 1, hex("00000000"))), "ipv4, icmp"),
        Case(
            "an error whose quote ends inside a header",
            icmp(Packet.icmp(3, 1, hex("00000000") + quoted4.prefix(12))),
            "ipv4, icmp, ipv4 (cut short)"
        ),
        Case(
            "an error that quotes an error's start",
            icmp(Packet.icmp(
                3,
                1,
                hex("00000000")
                    + Packet.ipv4(1, Packet.icmp(3, 1, hex("00000000") + quoted4))
            )),
            "ipv4, icmp, ipv4, icmp, ipv4, udp"
        ),
        Case(
            "a quoted length past the message",
            icmp(Packet.icmp(3, 1, hex("00 08 0000") + quoted4)),
            "ipv4, icmp (malformed length)"
        ),
        Case(
            "a quoted length of the whole message",
            icmp(Packet.icmp(3, 1, hex("00 07 0000") + quoted4)),
            "ipv4, icmp, ipv4, udp"
        ),
        Case("a type no decoder reads", icmp(Packet.icmp(42, 0, hex("0102"))), "ipv4, icmp, data (noDecoder)"),
        Case("a message of three bytes", icmp([8, 0, 0]), "ipv4, icmp (malformed endsInside)"),
    ]

    static let messages6: [Case] = [
        Case("an echo request", icmpv6(Packet.icmp(128, 0, hex("00010002 aabb"))), "ipv6, icmpv6, data (noDecoder)"),
        Case("an echo reply", icmpv6(Packet.icmp(129, 0, hex("00010002"))), "ipv6, icmpv6"),
        Case(
            "a packet too big",
            icmpv6(Packet.icmp(2, 0, hex("00000500") + quoted6)),
            "ipv6, icmpv6, ipv6, udp"
        ),
        Case(
            "a parameter problem",
            icmpv6(Packet.icmp(4, 1, hex("00000028") + quoted6)),
            "ipv6, icmpv6, ipv6, udp"
        ),
        Case(
            "an unreachable destination",
            icmpv6(Packet.icmp(1, 4, hex("00000000") + quoted6)),
            "ipv6, icmpv6, ipv6, udp"
        ),
        Case(
            "a quoted length of the whole message",
            icmpv6(Packet.icmp(3, 0, hex("06 000000") + quoted6)),
            "ipv6, icmpv6, ipv6, udp"
        ),
        Case(
            "a quoted length past the message",
            icmpv6(Packet.icmp(3, 0, hex("07 000000") + quoted6)),
            "ipv6, icmpv6 (malformed length)"
        ),
        Case(
            "a listener report, which no decoder reads",
            icmpv6(Packet.icmp(143, 0, hex("00000001"))),
            "ipv6, icmpv6, data (noDecoder)"
        ),
        Case("a router solicitation with no options", icmpv6(Packet.icmp(133, 0, hex("00000000"))), "ipv6, icmpv6"),
        Case(
            "a neighbor solicitation that ends inside its target",
            icmpv6(Packet.icmp(135, 0, hex("00000000") + Packet.source6.dropLast())),
            "ipv6, icmpv6 (malformed endsInside)"
        ),
        Case(
            "an option of length zero",
            icmpv6(Packet.icmp(133, 0, hex("00000000 0100") + Packet.here)),
            "ipv6, icmpv6 (malformed optionLength)"
        ),
        Case(
            "an option past the message",
            icmpv6(Packet.icmp(133, 0, hex("00000000 0102") + Packet.here)),
            "ipv6, icmpv6 (malformed optionLength)"
        ),
        Case(
            "a prefix of the wrong length",
            icmpv6(Packet.icmp(133, 0, hex("00000000 0301 000000000000"))),
            "ipv6, icmpv6 (malformed optionLength)"
        ),
        Case(
            "an MTU of the wrong length",
            icmpv6(Packet.icmp(
                133,
                0,
                hex("00000000 0502")
                    + [UInt8](repeating: 0, count: 14)
            )),
            "ipv6, icmpv6 (malformed optionLength)"
        ),
    ]

    @Test(arguments: messages)
    func `an ICMP message for IPv4 is read by its type`(_ test: Case) {
        let tree = decode(test.packet, .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test(arguments: messages6)
    func `an ICMP message for IPv6 is read by its type`(_ test: Case) {
        let tree = decode(test.packet, .ipv6)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }
}

/// Neighbor Discovery: the fields of its messages and options.
@Suite("Layers: Neighbor Discovery")
struct NeighborDiscoveryTests {
    @Test func `a router advertisement decodes with its options`() {
        let options = hex("0101") + Packet.here + hex("0501 0000 000005dc")
            + hex("0304 40 c0 00278d00 00093a80 00000000 20010db8 00000001 00000000 00000000")
            + hex("1901 0102 03040506")
        let message = Packet.icmp(134, 0, hex("40 80 0708 00000001 00000002") + options)
        let tree = decode(Packet.ipv6(58, message), .ipv6)
        #expect(tree.outline(.icmpv6) == """
        icmpv6 40..<112
          - type 40..<41 = 134
          - code 41..<42 = 0
          - checksum 42..<44 = 61453
          - hopLimit 44..<45 = 64
          - managedAddresses 45..<46 bits 0..<1 = yes
          - otherSettings 45..<46 bits 1..<2 = no
          - isHomeAgent 45..<46 bits 2..<3 = no
          - routerPreference 45..<46 bits 3..<5 = 0
          - isProxy 45..<46 bits 5..<6 = no
          - reserved 45..<46 bits 6..<8 = 0
          - routerLifetime 46..<48 = 1800
          - reachableTime 48..<52 = 1
          - retransmitTime 52..<56 = 2
          - option 56..<64
            - optionType 56..<57 = 1
            - optionLength 57..<58 = 8 bytes (1)
            - hardwareAddress 58..<64 = 00:00:5e:00:53:01
          - option 64..<72
            - optionType 64..<65 = 5
            - optionLength 65..<66 = 8 bytes (1)
            - reserved 66..<68 = 0
            - mtu 68..<72 = 1500
          - option 72..<104
            - optionType 72..<73 = 3
            - optionLength 73..<74 = 32 bytes (4)
            - prefixLength 74..<75 = 64
            - isOnLink 75..<76 bits 0..<1 = yes
            - isAutonomous 75..<76 bits 1..<2 = yes
            - reserved 75..<76 bits 2..<8 = 0
            - validLifetime 76..<80 = 2592000
            - preferredLifetime 80..<84 = 604800
            - reserved 84..<88 = 0
            - prefix 88..<104 = 2001:db8:0:1::
          - option 104..<112
            - optionType 104..<105 = 25
            - optionLength 105..<106 = 8 bytes (1)
            - optionData 106..<112 = bytes
        """)
    }

    @Test func `a neighbor's answer gives its flags, its target and its hardware address`() {
        let message = Packet.icmp(136, 0, hex("60000000") + Packet.source6 + hex("0201") + Packet.here)
        #expect(decode(Packet.ipv6(58, message), .ipv6).outline(.icmpv6) == """
        icmpv6 40..<72
          - type 40..<41 = 136
          - code 41..<42 = 0
          - checksum 42..<44 = 61453
          - isRouter 44..<45 bits 0..<1 = no
          - isSolicited 44..<45 bits 1..<2 = yes
          - isOverride 44..<45 bits 2..<3 = yes
          - reserved 44..<48 bits 3..<32 = 0
          - target 48..<64 = 2001:db8::a
          - option 64..<72
            - optionType 64..<65 = 2
            - optionLength 65..<66 = 8 bytes (1)
            - hardwareAddress 66..<72 = 00:00:5e:00:53:01
        """)
    }

    @Test func `a redirect gives both addresses and keeps the packet's start as bytes`() {
        let message = Packet.icmp(
            137,
            0,
            hex("00000000") + Packet.source6 + Packet.destination6
                + hex("0402 000000000000 6000000000001140")
        )
        #expect(decode(Packet.ipv6(58, message), .ipv6).outline(.icmpv6) == """
        icmpv6 40..<96
          - type 40..<41 = 137
          - code 41..<42 = 0
          - checksum 42..<44 = 61453
          - reserved 44..<48 = 0
          - target 48..<64 = 2001:db8::a
          - destination 64..<80 = 2001:db8:0:1::14
          - option 80..<96
            - optionType 80..<81 = 4
            - optionLength 81..<82 = 16 bytes (2)
            - optionData 82..<96 = bytes
        """)
    }

    /// Nothing in the first fragment of a message says where the message ends, only that it goes on. Its options are
    /// read as far as they go, and the message is cut short, between two options as inside one.
    @Test(arguments: [0, 3])
    func `the options of a message whose end is not known are read as far as they go`(missing: Int) {
        let message = Packet.icmp(133, 0, hex("00000000 0101") + Packet.here + hex("0201") + Packet.there)
        let packet = Packet.ipv6(
            44,
            Packet.fragmentHeader(next: 58, offset: 0, hasMore: true)
                + message.dropLast(missing)
        )
        let tree = decode(packet, .ipv6)
        #expect(tree.summary == "ipv6, icmpv6 (cut short)")
        #expect(tree.layer(.icmpv6)?.fields.count { $0.name == .icmpv6(.option) } == 2)
        #expect(tree.layer(.icmpv6)?.field(.icmpv6(.optionsNotRead)) == nil)
        #expect(tree.layer(.icmpv6)?.missingBytes == .unknown(.notReported))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// More to come does not excuse what is here: an option of length zero is a fault wherever the message ends.
    @Test func `an option that breaks the format is a fault in a message whose end is not known`() {
        let message = Packet.icmp(133, 0, hex("00000000 0101") + Packet.here + hex("0200") + Packet.there)
        let fragment = Packet.fragmentHeader(next: 58, offset: 0, hasMore: true) + message
        let tree = decode(Packet.ipv6(44, fragment), .ipv6)
        #expect(tree.summary == "ipv6, icmpv6 (malformed optionLength)")
        #expect(tree.layer(.icmpv6)?.fields.last?.name == .undecoded)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a hardware address of another length is bytes`() throws {
        let option = hex("0102") + [UInt8](repeating: 1, count: 14)
        let tree = decode(Packet.ipv6(58, Packet.icmp(133, 0, hex("00000000") + option)), .ipv6)
        let icmpv6 = try #require(tree.layer(.icmpv6))
        #expect(icmpv6.condition == .decoded)
        #expect(icmpv6.field(.icmpv6(.optionData))?.range == 50 ..< 64)
    }
}
