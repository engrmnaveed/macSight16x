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

    /// Each header takes 6 bytes, and the first starts at byte 56.
    @Test(arguments: [(127, 127), (128, 128), (129, 128), (1000, 128)])
    func `an HTTP message's headers are read up to 128 lines, and the rest are hidden`(count: Int, read: Int) throws {
        let tree = decode(Packet.httpPacket(HostileMessages.headers(count, "A: b")), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        let http = try #require(tree.layer(.http))
        #expect(http.fields.count { $0.name == .http(.header) } == read)
        let unread = http.field(.http(.headersNotRead))
        #expect(unread?.range == (count == read ? nil : 56 + read * 6 ..< 56 + count * 6))
        #expect(unread == nil || unread?.value == .hidden)
        #expect(http.field(.http(.headersEnd))?.range == 56 + count * 6 ..< 58 + count * 6)
    }

    /// Of a header whose value is shown, and of one whose value is hidden.
    @Test(arguments: ["A", "Cookie"])
    func `each line that a header goes on in is one of the 128`(name: String) throws {
        let header = name + ": b" + String(repeating: "\r\n c", count: 99)
        let http = try #require(
            decode(Packet.httpPacket(HostileMessages.headers(2, header)), .ipv4).layer(.http)
        )
        let headers = http.fields.filter { $0.name == .http(.header) }
        #expect(headers.map { $0.parts.count { $0.name == .http(.headerValue) } } == [100, 28])
        // What is left of the second header: 72 lines of 4 bytes.
        #expect(http.field(.http(.headersNotRead))?.range.count == 72 * 4)
    }

    @Test func `headers past the most that are read are cut short when their end is not here`() {
        let message = Array(HostileMessages.headers(200, "A: b").dropLast(2))
        let tree = decode(Packet.httpPacket(message), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http (cut short)")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        #expect(tree.layer(.http)?.fields.last?.name == .http(.headersNotRead))
        #expect(tree.layer(.http)?.fields.last?.range == 56 + 128 * 6 ..< 56 + 200 * 6)
    }
}

/// Messages made to cost the decoders the most.
enum HostileMessages {
    /// A DHCP message of 32,000 options, 256 of them read, that all have to be looked at to know what the name fields
    /// hold.
    static let options = Packet.dhcpPacket(
        Packet.dhcp([[UInt8]](repeating: [100, 0], count: 32000).flatMap(\.self) + hex("340103 ff"))
    )

    /// The longest name that is looked through, of the letter that most of the words that hide a value start with.
    static let name = String(repeating: "s", count: SecretNames.limit)

    /// Text with 980 parameters of that name, none of them hidden.
    static let parameters = String(repeating: name + "=", count: 980)

    /// A request with `count` times the same header.
    static func headers(_ count: Int, _ header: String) -> [UInt8] {
        Array("GET / HTTP/1.1\r\n".utf8) + [[UInt8]](repeating: Array((header + "\r\n").utf8), count: count)
            .flatMap(\.self) + Array("\r\n".utf8)
    }
}
