// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// RFC 2675: IPv6 packets whose payload is longer than their header can say, and UDP datagrams that leave their length
/// to the packet.
@Suite("Layers: jumbo payloads")
struct JumboPayloadTests {
    typealias Case = PacketCase

    static let udp = Packet.udp([1, 2, 3, 4])

    /// A packet whose jumbo payload option gives the length of what follows the fixed header, as it should.
    static func jumbo(_ next: UInt8, _ rest: [UInt8]) -> [UInt8] {
        let options = Packet.optionsHeader(next: next, Packet.jumboOption(8 + rest.count))
        return Packet.ipv6(0, options + rest, payloadLength: 0)
    }

    static let datagram = Packet.udp([UInt8](repeating: 3, count: 70000), length: 0)

    @Test func `a jumbo payload ends where its option says, and its datagram where it does`() throws {
        let tree = decode(Self.jumbo(17, Self.datagram) + [9, 9], .ipv6)
        #expect(tree.summary == "ipv6, udp, data (noDecoder), data (noDecoder)")
        #expect(tree.layers.map(\.range) == [0 ..< 70056, 70056 ..< 70058])
        let ipv6 = try #require(tree.layer(.ipv6))
        #expect(ipv6.field(.ipv6(.jumboLength))?.value == .size(bytes: 70016, written: 70016))
        #expect(tree.layer(.udp)?.range == 48 ..< 70056)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a jumbo payload that was not kept whole is cut and not malformed`() {
        let kept = Array(Self.jumbo(17, Self.datagram).prefix(57))
        let tree = decode(kept, .ipv6, originalLength: 70056)
        #expect(tree.summary == "ipv6, udp, data (noDecoder)")
        #expect(tree.everyLayer.map(\.missingBytes) == [.known(69999), .known(69999), .known(69999)])
    }

    /// §3 lists four errors: neither length, both, one the header could have said, and a Fragment header.
    static let errors: [Case] = [
        Case(
            "neither length",
            Packet.ipv6(0, Packet.optionsHeader(next: 17) + udp, payloadLength: 0),
            "ipv6 (malformed length)"
        ),
        Case(
            "both lengths",
            Packet.ipv6(0, Packet.optionsHeader(next: 17, Packet.jumboOption(65536)) + udp),
            "ipv6 (malformed length)"
        ),
        Case(
            "the greatest length the header could have said",
            jumbo(253, [UInt8](repeating: 3, count: 65527)),
            "ipv6 (malformed length)"
        ),
        Case(
            "the least it could not, which is no error",
            jumbo(253, [UInt8](repeating: 3, count: 65528)),
            "ipv6, data (noDecoder)"
        ),
        Case(
            "a Fragment header",
            jumbo(44, Packet.fragmentHeader(next: 17, offset: 0, hasMore: false) + datagram),
            "ipv6 (malformed jumboFragment)"
        ),
        Case(
            "a Fragment header with more to come",
            jumbo(44, Packet.fragmentHeader(next: 17, offset: 0, hasMore: true) + datagram),
            "ipv6 (malformed jumboFragment)"
        ),
        Case(
            "a later fragment, after another header",
            jumbo(
                60,
                Packet.optionsHeader(next: 44)
                    + Packet.fragmentHeader(next: 17, offset: 9, hasMore: false) + datagram
            ),
            "ipv6 (malformed jumboFragment)"
        ),
        Case(
            "a length past the packet",
            Packet.ipv6(0, Packet.optionsHeader(next: 17, Packet.jumboOption(65536)) + udp, payloadLength: 0),
            "ipv6 (malformed length)"
        ),
        Case(
            "an option of another length",
            Packet.ipv6(0, Packet.optionsHeader(next: 17, hex("c203 000001")) + udp, payloadLength: 0),
            "ipv6 (malformed optionLength)"
        ),
    ]

    @Test(arguments: errors)
    func `a jumbo payload is held to the four rules of its option`(_ test: Case) {
        let tree = decode(test.packet, .ipv6)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// The fields are kept, so a person sees both the option and the header that do not go together.
    @Test func `a jumbo payload in fragments shows its option and its Fragment header`() throws {
        let fragment = Packet.fragmentHeader(next: 17, offset: 0, hasMore: true)
        let tree = decode(Self.jumbo(44, fragment + Self.datagram), .ipv6)
        let ipv6 = try #require(tree.layer(.ipv6))
        #expect(ipv6.field(.ipv6(.jumboLength))?.value == .size(bytes: 70024, written: 70024))
        #expect(ipv6.field(.ipv6(.fragment))?.range == 48 ..< 56)
        #expect(ipv6.field(.ipv6(.fragment))?.parts.last?.name == .ipv6(.identification))
        #expect(ipv6.fields.last?.name == .undecoded)
        #expect(ipv6.fields.last?.range == 56 ..< tree.bytes.count)
    }

    /// RFC 8200 §4.2: an option may be for one of the two headers only, as this one is (RFC 2675 §2).
    @Test func `the option's number in a Destination Options header is another option`() throws {
        // Of the length a jumbo payload option has, and of another.
        let options = Packet.jumboOption(70000) + hex("c202 0102")
        let tree = decode(Packet.ipv6(60, Packet.optionsHeader(next: 17, options) + Self.udp), .ipv6)
        #expect(tree.summary == "ipv6, udp, data (noDecoder)")
        let ipv6 = try #require(tree.layer(.ipv6))
        #expect(ipv6.field(.ipv6(.jumboLength)) == nil)
        #expect(ipv6.field(.ipv6(.optionType))?.value == .number(0xC2))
        #expect(ipv6.field(.ipv6(.optionData))?.range == 44 ..< 48)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    // MARK: UDP

    /// §4: a receiver takes a length of zero as what the IPv6 packet has left, whether or not it is a jumbo payload.
    /// Only a sender is held to use it for more than 65,535 bytes.
    @Test(arguments: [0, 1, 65527, 65528])
    func `in IPv6 a datagram whose length is zero ends where the packet does`(count: Int) {
        let datagram = Packet.udp([UInt8](repeating: 3, count: count), length: 0)
        let packet = datagram.count > 65535 ? Self.jumbo(17, datagram) : Packet.ipv6(17, datagram)
        // The packet ends before the bytes there are.
        let tree = decode(packet + [9], .ipv6)
        #expect(tree.summary == "ipv6, udp" + (count > 0 ? ", data (noDecoder)" : "") + ", data (noDecoder)")
        #expect(tree.layer(.udp)?.field(.udp(.length))?.value == .size(bytes: 0, written: 0))
        #expect(tree.layer(.udp)?.range == packet.count - datagram.count ..< packet.count)
        #expect(tree.layer(.udp)?.missingBytes == .known(0))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    /// The other ways a datagram's length can be zero or its end unknown. Only IPv6 gives a length of zero a meaning,
    /// and it is the packet next to the datagram that counts.
    static let zeros: [Case] = [
        Case("in IPv4", Packet.ipv4(17, Packet.udp([1], length: 0)), "ipv4, udp (malformed length)"),
        Case(
            "in the first fragment of an IPv4 packet",
            Packet.ipv4(17, Packet.udp([1, 2, 3, 4, 5, 6, 7, 8], length: 0), fragment: 0x2000),
            "ipv4, udp (malformed length)"
        ),
        Case(
            "in IPv4 in IPv6",
            Packet.ipv6(4, Packet.ipv4(17, Packet.udp([1], length: 0))),
            "ipv6, ipv4, udp (malformed length)"
        ),
        Case(
            "in IPv6 in IPv4",
            Packet.ipv4(41, Packet.ipv6(17, Packet.udp([1], length: 0))),
            "ipv4, ipv6, udp, data (noDecoder)"
        ),
        Case(
            "in the first fragment of an IPv6 packet",
            Packet.ipv6(44, Packet.fragmentHeader(next: 17, offset: 0, hasMore: true) + Packet.udp([1], length: 0)),
            "ipv6, udp, data (noDecoder)"
        ),
        Case(
            "a length of one in IPv6, which no RFC gives a meaning",
            Packet.ipv6(17, Packet.udp([1], length: 1)),
            "ipv6, udp (malformed length)"
        ),
    ]

    @Test(arguments: zeros)
    func `a datagram's length of zero has a meaning in IPv6 only`(_ test: Case) {
        let tree = decode(test.packet, .raw)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a datagram of no stated length in a first fragment may go on`() {
        let fragment = Packet.fragmentHeader(next: 17, offset: 0, hasMore: true)
        let tree = decode(Packet.ipv6(44, fragment + Packet.udp([1], length: 0)), .ipv6)
        #expect(tree.layer(.udp)?.missingBytes == .unknown(.notReported))
    }
}
