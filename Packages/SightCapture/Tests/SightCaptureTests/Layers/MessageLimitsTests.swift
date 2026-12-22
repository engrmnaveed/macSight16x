// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// The limits on the messages that TCP and UDP carry: what is past one is kept as bytes and is never an error.
@Suite("Layers: limits of messages")
struct MessageLimitsTests {
    /// The parts named `name` of a message whose packet is right.
    static func parts(_ packet: [UInt8], _ name: LayerFieldName.DHCP) throws -> [Range<Int>] {
        let tree = decode(packet, .ipv4)
        #expect(tree.summary == "ipv4, udp, dhcp")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        return try #require(tree.layer(.dhcp)).everyPart(.dhcp(name)).map(\.range)
    }

    /// An option of 255 codes leaves one value of the share: one address of the next option's two, and none of the one
    /// after.
    @Test func `a DHCP message's options give up to 256 values`() throws {
        let options = Packet.option(55, [UInt8](repeating: 1, count: 255))
            + Packet.option(3, [192, 0, 2, 1, 192, 0, 2, 2]) + Packet.option(6, [192, 0, 2, 53]) + [255]
        let packet = Packet.dhcpPacket(Packet.dhcp(options))
        #expect(try Self.parts(packet, .requestedOption).count == 255)
        #expect(try Self.parts(packet, .router) == [527 ..< 531])
        #expect(try Self.parts(packet, .nameServer).isEmpty)
        #expect(try Self.parts(packet, .optionsNotRead) == [531 ..< 535, 537 ..< 541])
    }

    /// The name field's 22 options, its End among them, are read first and leave 234 of the share for the 242 others.
    @Test func `a DHCP message's lists of options take from the packet's one share`() throws {
        let some = [[UInt8]](repeating: [100, 1, 0], count: 21).flatMap(\.self) + [255]
        let many = [[UInt8]](repeating: [101, 1, 0], count: 240).flatMap(\.self)
        let packet = Packet.dhcpPacket(Packet.dhcp(hex("340102") + many + [255], serverName: some))
        let codes = try Self.parts(packet, .optionCode)
        #expect(codes.count == 256)
        #expect(codes.count { $0.lowerBound < 136 } == 22)
        #expect(try Self.parts(packet, .optionsNotRead) == [268 + 234 * 3 ..< 268 + 241 * 3 + 1])
    }

    @Test func `a DHCP message has no options left when the layers around it took them`() throws {
        let used = Packet.optionsHeader(next: 60, [UInt8](repeating: 0, count: 254))
        let last = Packet.optionsHeader(next: 17, [0, 0, 0, 0, 0, 0])
        let packet = Packet.ipv6(60, used + last + Packet.udp(DHCPReaderTests.discover, to: 67))
        let tree = decode(packet, .ipv6)
        #expect(tree.summary == "ipv6, udp, dhcp")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        let dhcp = try #require(tree.layer(.dhcp))
        #expect(dhcp.everyPart(.dhcp(.option)).isEmpty)
        #expect(dhcp.everyPart(.dhcp(.optionsNotRead)).map(\.range.count) == [43])
    }
}

/// Messages made to cost the decoders the most.
enum HostileMessages {
    /// A DHCP message of 32,000 options, 256 of them read, that all have to be looked at to know what the name fields
    /// hold.
    static let options = Packet.dhcpPacket(
        Packet.dhcp([[UInt8]](repeating: [100, 0], count: 32000).flatMap(\.self) + hex("340103 ff"))
    )
}
