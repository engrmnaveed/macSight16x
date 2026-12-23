// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// Whole packets, the trees they decode to, and what a tree gives its reader.
@Suite("Layer trees")
struct LayerTreeTests {
    @Test func `a TCP segment in IPv4 in Ethernet decodes to its whole tree`() {
        let options = hex("020405b4 0101 080a 00000001 00000002")
        let packet = Packet.ethernet(0x0800, Packet.ipv4(6, Packet.tcp([1, 2, 3], options: options), fragment: 0x4000))
        #expect(decode(packet).outline == Self.segment)
    }

    static let segment = """
    ethernet 0..<73
      - destination 0..<6 = 00:00:5e:00:53:02
      - source 6..<12 = 00:00:5e:00:53:01
      - type 12..<14 = 2048
      ipv4 14..<73
        - version 14..<15 bits 0..<4 = 4
        - headerLength 14..<15 bits 4..<8 = 20 bytes (5)
        - differentiatedServices 15..<16 bits 0..<6 = 0
        - congestion 15..<16 bits 6..<8 = 0
        - totalLength 16..<18 = 59 bytes (59)
        - identification 18..<20 = 4660
        - flags 20..<21 bits 0..<3
          - reservedFlag 20..<21 bits 0..<1 = no
          - dontFragment 20..<21 bits 1..<2 = yes
          - moreFragments 20..<21 bits 2..<3 = no
        - fragmentOffset 20..<22 bits 3..<16 = 0 bytes (0)
        - timeToLive 22..<23 = 64
        - protocol 23..<24 = 6
        - checksum 24..<26 = 43981
        - source 26..<30 = 192.0.2.10
        - destination 30..<34 = 198.51.100.20
        tcp 34..<73
          - sourcePort 34..<36 = 49152
          - destinationPort 36..<38 = 443
          - sequence 38..<42 = 287454020
          - acknowledgment 42..<46 = 1432778632
          - headerLength 46..<47 bits 0..<4 = 36 bytes (9)
          - reserved 46..<47 bits 4..<7 = 0
          - flags 46..<48 bits 7..<16
            - accurateCongestion 46..<47 bits 7..<8 = no
            - congestionWindowReduced 47..<48 bits 0..<1 = no
            - congestionEcho 47..<48 bits 1..<2 = no
            - urgent 47..<48 bits 2..<3 = no
            - acknowledge 47..<48 bits 3..<4 = yes
            - push 47..<48 bits 4..<5 = yes
            - reset 47..<48 bits 5..<6 = no
            - synchronize 47..<48 bits 6..<7 = no
            - finish 47..<48 bits 7..<8 = no
          - window 48..<50 = 4096
          - checksum 50..<52 = 48879
          - urgentPointer 52..<54 = 0
          - options 54..<70
            - option 54..<58
              - optionKind 54..<55 = 2
              - optionLength 55..<56 = 4 bytes (4)
              - maximumSegmentSize 56..<58 = 1460
            - option 58..<59
              - optionKind 58..<59 = 1
            - option 59..<60
              - optionKind 59..<60 = 1
            - option 60..<70
              - optionKind 60..<61 = 8
              - optionLength 61..<62 = 10 bytes (10)
              - timestamp 62..<66 = 1
              - timestampEcho 66..<70 = 2
          data 70..<73 not decoded: noDecoder
    """

    @Test func `a UDP datagram in IPv6 in a tagged frame decodes to its whole tree`() {
        // A traffic class of 0x2e << 2 | 1 and a flow label of 0x12345.
        var inner = Packet.ipv6(17, Packet.udp([1, 2]))
        inner.replaceSubrange(0 ..< 4, with: hex("6b912345"))
        #expect(decode(Packet.ethernet(0x86DD, inner, tags: [hex("8100 b00a")])).outline == """
        ethernet 0..<68
          - destination 0..<6 = 00:00:5e:00:53:02
          - source 6..<12 = 00:00:5e:00:53:01
          - tag 12..<16
            - tagType 12..<14 = 33024
            - tagPriority 14..<15 bits 0..<3 = 5
            - tagDropEligible 14..<15 bits 3..<4 = yes
            - tagVLAN 14..<16 bits 4..<16 = 10
          - type 16..<18 = 34525
          ipv6 18..<68
            - version 18..<19 bits 0..<4 = 6
            - differentiatedServices 18..<20 bits 4..<10 = 46
            - congestion 19..<20 bits 2..<4 = 1
            - flowLabel 19..<22 bits 4..<24 = 74565
            - payloadLength 22..<24 = 10 bytes (10)
            - nextHeader 24..<25 = 17
            - hopLimit 25..<26 = 64
            - source 26..<42 = 2001:db8::a
            - destination 42..<58 = 2001:db8:0:1::14
            udp 58..<68
              - sourcePort 58..<60 = 49153
              - destinationPort 60..<62 = 53
              - length 62..<64 = 10 bytes (10)
              - checksum 64..<66 = 51966
              data 66..<68 not decoded: noDecoder
        """)
    }

    static let ipv4 = Packet.ipv4(17, Packet.udp())
    static let ipv6 = Packet.ipv6(17, Packet.udp())

    @Test(arguments: zip([PcapngLinkType.ethernet, .raw, .raw, .raw, .ipv4, .ipv6, .null, .init(rawValue: 65000)], [
        PacketCase("a frame", Packet.ethernet(0x0800, ipv4), "ethernet, ipv4, udp"),
        PacketCase("IPv4 by its first four bits", ipv4, "ipv4, udp"),
        PacketCase("IPv6 by its first four bits", ipv6, "ipv6, udp"),
        PacketCase("neither", [0x50, 1, 2, 3], "data (noDecoder)"),
        PacketCase("IPv4", ipv4, "ipv4, udp"),
        PacketCase("IPv6", ipv6, "ipv6, udp"),
        PacketCase("a loopback packet", [2, 0, 0, 0] + ipv4, "data (linkType)"),
        PacketCase("an unknown link", [1, 2, 3], "data (linkType)"),
    ]))
    func `the link type says what a packet starts with`(linkType: PcapngLinkType, test: PacketCase) {
        let tree = decode(test.packet, linkType)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a packet with no bytes has no layers, and one whose bytes were not kept has one that is cut`() {
        #expect(decode([]).layers.isEmpty)
        #expect(decode([], .raw).layers.isEmpty)
        let notKept = decode([], originalLength: 60)
        #expect(notKept.outline == "ethernet 0..<0 cut short, 60 missing")
        #expect(notKept.missingBytes == 60)
    }

    @Test func `bytes past the end of an IP packet with nothing around it are a layer of their own`() {
        let packet = Packet.ipv4(17, Packet.udp([1]))
        let tree = decode(packet + [9, 9, 9], .raw)
        #expect(tree.summary == "ipv4, udp, data (noDecoder), data (noDecoder)")
        #expect(tree.layers.map(\.range) == [0 ..< 29, 29 ..< 32])
        #expect(tree.path.map(\.kind) == [.ipv4, .udp, .data])
    }

    /// An IP packet of 29 bytes, with `kept` bytes after it here and `length` in all on the wire. Around it an
    /// Ethernet frame counts what is missing; with nothing around it, the layer of the bytes after it does; and with
    /// none of those, only the tree.
    @Test(arguments: [(0, 129, [0]), (3, 129, [0, 97]), (3, 32, [0, 0]), (0, 29, [0])])
    func `bytes missing after an IP packet are counted`(kept: Int, length: Int, layers: [Int]) {
        let packet = Packet.ipv4(17, Packet.udp([1])) + [UInt8](repeating: 9, count: kept)
        let raw = decode(packet, .raw, originalLength: length)
        #expect(raw.layers.map(\.missingBytes) == layers.map { .known($0) })
        #expect(raw.missingBytes == length - packet.count)
        let framed = decode(Packet.ethernet(0x0800, packet), originalLength: 14 + length)
        #expect(framed.layers.map(\.missingBytes) == [.known(length - packet.count)])
        #expect(framed.missingBytes == length - packet.count)
        #expect(framed.layer(.ipv4)?.missingBytes == .known(0))
        for tree in [raw, framed] {
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }

    @Test func `the path stops before a quoted packet`() throws {
        let quoted = Packet.ipv4(6, Packet.tcp())
        let tree = decode(Packet.ipv4(1, Packet.icmp(11, 0, hex("00000000") + quoted)), .raw)
        #expect(tree.path.map(\.kind) == [.ipv4, .icmp])
        #expect(tree.layer(.tcp) == nil)
        let icmp = try #require(tree.layer(.icmp))
        #expect(icmp.carried.map(\.kind) == [.ipv4])
        #expect(icmp.carried.map(\.isQuoted) == [true])
    }

    @Test func `a field is found by name in its layer, inside a group too, and its bytes are the tree's`() throws {
        let tree = decode(Packet.ipv4(6, Packet.tcp(options: hex("020405b4"), flags: 0x02)), .raw)
        let tcp = try #require(tree.layer(.tcp))
        #expect(tcp.field(.tcp(.synchronize))?.value == .flag(true))
        #expect(tcp.field(.tcp(.windowScale)) == nil)
        #expect(tcp.field(.ipv4(.source)) == nil)
        let size = try #require(tcp.field(.tcp(.maximumSegmentSize)))
        #expect(size.value.written == 1460)
        #expect(tree.untrusted(size.range).elementsEqual([0x05, 0xB4]))
        #expect(tree.untrusted(38 ..< 1000).count == tree.bytes.count - 38)
        #expect(tree.untrusted(1000 ..< 2000).isEmpty)
    }

    @Test func `a captured packet decodes by its interface's link type and both of its lengths`() {
        let bytes = Packet.ipv4(17, Packet.udp([UInt8](repeating: 7, count: 100)))
        let packet = PcapngPacket(
            interfaceID: 0,
            timestamp: 0,
            originalLength: UInt32(bytes.count),
            data: PcapngBytes(Array(bytes.prefix(50)))
        )
        let tree = LayerTree(decoding: packet, linkType: .raw)
        #expect(tree.summary == "ipv4, udp, data (noDecoder)")
        #expect(tree.everyLayer.map(\.missingBytes) == [.known(78), .known(78), .known(78)])
        #expect(tree.missingBytes == 78)
    }

    /// The reader lets through a packet whose stated length is below the bytes it has. The bytes are there, so the
    /// length is not believed, down to a length of nothing.
    @Test(arguments: [PcapngLinkType.ethernet, .raw, .null], [0, 10, 28])
    func `a length on the wire below the bytes kept is taken as theirs`(linkType: PcapngLinkType, length: UInt32) {
        // An IP packet of 28 bytes with four after it.
        let packet = Packet.ipv4(17, Packet.udp()) + [1, 2, 3, 4]
        let bytes = PcapngBytes(linkType == .ethernet ? Packet.ethernet(0x0800, packet) : packet)
        let stated = PcapngPacket(interfaceID: 0, timestamp: 0, originalLength: length, data: bytes)
        let tree = LayerTree(decoding: stated, linkType: linkType)
        #expect(tree == LayerTree(decoding: bytes, originalLength: bytes.count, linkType: linkType))
        #expect(tree.missingBytes == 0)
        #expect(tree.everyLayer.allSatisfy { $0.missingBytes == .known(0) })
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `every name is its own and belongs to a layer`() {
        let names: [LayerFieldName] = LayerFieldName.Ethernet.allCases.map { .ethernet($0) }
            + LayerFieldName.ARP.allCases.map { .arp($0) } + LayerFieldName.IPv4.allCases.map { .ipv4($0) }
            + LayerFieldName.IPv6.allCases.map { .ipv6($0) } + LayerFieldName.ICMP.allCases.map { .icmp($0) }
            + LayerFieldName.ICMPv6.allCases.map { .icmpv6($0) } + LayerFieldName.TCP.allCases.map { .tcp($0) }
            + LayerFieldName.UDP.allCases.map { .udp($0) } + LayerFieldName.DHCP.allCases.map { .dhcp($0) }
            + LayerFieldName.HTTP.allCases.map { .http($0) }
        #expect(Set(names).count == names.count)
        #expect(Set(names.map(\.parts.kind)) == Set(LayerKind.allCases.filter { $0 != .data }))
    }
}
