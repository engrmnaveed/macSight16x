// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Every chain in a packet stops at its stated limit, one past which is shown as not decoded and never as an error.
@Suite("Layers: limits")
struct LayerLimitsTests {
    @Test func `a frame's third tag is not read`() throws {
        let tag = hex("8100 0001")
        let two = decode(Packet.ethernet(0x0800, Packet.ipv4(17, Packet.udp()), tags: [tag, tag]))
        #expect(two.summary == "ethernet, ipv4, udp")
        let three = decode(Packet.ethernet(0x0800, Packet.ipv4(17, Packet.udp()), tags: [tag, tag, tag]))
        #expect(three.summary == "ethernet, data (limit)")
        let data = try #require(three.layers[0].carried.first)
        #expect(data.range.lowerBound == 20)
        #expect(LayerTreeCheck.problems(of: three).isEmpty)
    }

    @Test(arguments: [(16, "ipv6, udp"), (17, "ipv6, data (limit)"), (400, "ipv6, data (limit)")])
    func `an IPv6 packet's chain of headers stops at 16`(count: Int, summary: String) throws {
        // A routing header of no route, which takes no option from the packet's share.
        let headers = (0 ..< count).flatMap { [$0 == count - 1 ? 17 : 43, 0, 4, 0, 0, 0, 0, 0] as [UInt8] }
        let tree = decode(Packet.ipv6(43, headers + Packet.udp()), .ipv6)
        #expect(tree.summary == summary)
        let read = try #require(tree.layer(.ipv6)).fields.count { $0.name == .ipv6(.routing) }
        #expect(read == min(count, LayerLimits.extensionHeaders))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test(arguments: [(15, 1), (16, 0), (300, 0)])
    func `packets inside packets stop at 16 layers`(count: Int, transports: Int) {
        var packet = Packet.udp()
        for depth in 0 ..< count {
            packet = Packet.ipv4(depth == 0 ? 17 : 4, packet)
        }
        let tree = decode(packet, .ipv4)
        let kinds = tree.everyLayer.map(\.kind)
        #expect(kinds.count { $0 == .ipv4 } == min(count, LayerLimits.depth))
        #expect(kinds.count { $0 == .udp } == transports)
        #expect(tree.everyLayer.last?.condition == (transports == 1 ? .decoded : .notDecoded(.limit)))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a protocol named past the limit, of which there are no bytes, is not a layer`() {
        let packet = (0 ..< LayerLimits.depth).reduce([UInt8]()) { inner, _ in Packet.ipv4(4, inner) }
        let tree = decode(packet, .ipv4)
        #expect(tree.everyLayer.map(\.kind) == [LayerKind](repeating: .ipv4, count: 16))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// The sixteenth layer is an ICMP error, so the packet it quotes is not read. It is still not this packet's own.
    @Test func `a quoted packet past the limit is bytes that say they are quoted`() throws {
        let error = Packet.icmp(11, 0, hex("00000000") + Packet.ipv4(17, Packet.udp()))
        let packet = (0 ..< LayerLimits.depth - 1).reduce(error) { inner, depth in
            Packet.ipv4(depth == 0 ? 1 : 4, inner)
        }
        let tree = decode(packet, .ipv4)
        let last = try #require(tree.everyLayer.last)
        #expect(last.condition == .notDecoded(.limit))
        #expect(last.isQuoted)
        #expect(tree.path.last?.kind == .icmp)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// A Destination Options header of 256 or more options of one byte, then a segment with one of its own.
    @Test func `a packet's options are read up to 256, those of all its layers together`() throws {
        func packet(_ count: Int) -> [UInt8] {
            Packet.ipv6(
                60,
                Packet.optionsHeader(next: 6, [UInt8](repeating: 0, count: count))
                    + Packet.tcp([1], options: hex("020405b4"))
            )
        }
        // 254 leave two of the share, one of which the segment takes.
        let within = decode(packet(254), .ipv6)
        #expect(within.summary == "ipv6, tcp, data (noDecoder)")
        #expect(within.layer(.tcp)?.field(.tcp(.maximumSegmentSize)) != nil)

        // 262 are six more than the share, so the segment has none left.
        let past = decode(packet(262), .ipv6)
        #expect(past.summary == "ipv6, tcp, data (noDecoder)")
        let unread = try #require(past.layer(.ipv6)?.field(.ipv6(.optionsNotRead)))
        #expect(unread.range == 42 + 256 ..< 42 + 262)
        #expect(past.layer(.tcp)?.field(.tcp(.optionsNotRead))?.range == 324 ..< 328)
        #expect(past.layer(.tcp)?.field(.tcp(.maximumSegmentSize)) == nil)
        for tree in [within, past] {
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }

    @Test func `the options of IPv4 and of Neighbor Discovery take from the same share`() {
        let used = Packet.optionsHeader(next: 4, [UInt8](repeating: 0, count: 254)) + Packet.optionsHeader(next: 4)
        let ipv4 = decode(
            Packet.ipv6(60, [60] + used.dropFirst() + Packet.ipv4(17, Packet.udp(), options: [1, 1, 1, 1])),
            .ipv6
        )
        #expect(ipv4.summary == "ipv6, ipv4, udp")
        #expect(ipv4.layer(.ipv4)?.field(.ipv4(.optionsNotRead))?.range.count == 4)

        let message = Packet.icmp(133, 0, hex("00000000 0101") + Packet.here)
        let chain = [60] + used.dropFirst().dropLast(8) + Packet.optionsHeader(next: 58)
        let neighbor = decode(Packet.ipv6(60, chain + message), .ipv6)
        #expect(neighbor.summary == "ipv6, icmpv6")
        #expect(neighbor.layer(.icmpv6)?.field(.icmpv6(.optionsNotRead))?.range.count == 8)
    }

    /// The header says its length is in an option, and the option is past the packet's share.
    @Test func `a jumbo payload whose length is past the options read is at a limit and not malformed`() {
        let options = [UInt8](repeating: 0, count: 260) + Packet.jumboOption(70000)
        let packet = Packet.ipv6(0, Packet.optionsHeader(next: 17, options) + Packet.udp(), payloadLength: 0)
        let tree = decode(packet, .ipv6)
        #expect(tree.summary == "ipv6, data (limit)")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// The largest trees a packet can be made to give: the most layers of the most headers, and the most options of
    /// the kind with the most fields. Both stay far below one field for each byte of a large packet.
    @Test func `a hostile packet's tree has at most a few thousand fields`() {
        let most = [HostilePackets.nested, HostilePackets.options].map { packet in
            let tree = decode(packet, .ipv6)
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            return tree.everyLeaf.count
        }
        // Sixteen times 9 fields and sixteen headers of 6; then 9, 13, 256 options of 10 and the rest in one.
        #expect(most == [1680, 2583])
    }
}

/// Packets made to cost the decoders the most.
enum HostilePackets {
    /// Sixteen IPv6 packets inside one another, each with sixteen headers of the kind with the most fields for its
    /// length, and then as many bytes again as fill a packet of the greatest length without a jumbo payload.
    static let nested: [UInt8] = {
        var packet = [UInt8](repeating: 0xFF, count: 60000)
        for _ in 0 ..< LayerLimits.depth {
            let headers = (0 ..< LayerLimits.extensionHeaders).flatMap { index in
                Packet.fragmentHeader(
                    next: index == LayerLimits.extensionHeaders - 1 ? 41 : 44,
                    offset: 0,
                    hasMore: false
                )
            }
            packet = Packet.ipv6(44, headers + packet)
        }
        return packet
    }()

    /// A router advertisement of more Prefix Information options than are read.
    static let options: [UInt8] = {
        let prefix = hex("0304 40 c0 00278d00 00093a80 00000000 20010db8 00000001 00000000 00000000")
        let options = [[UInt8]](repeating: prefix, count: 2000).flatMap(\.self)
        return Packet.ipv6(58, Packet.icmp(134, 0, hex("40 80 0708 00000000 00000000") + options))
    }()
}
