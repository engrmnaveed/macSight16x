// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a filter reads of a decoded packet: its ends, its direction, its length, and who it belongs to. Its protocols
/// are in `FilterPacketProtocolTests`, and what is held back in `FilterPacketWithheldTests`.
struct FilterPacketTests {
    private static let here = Endpoint.here
    private static let there = Endpoint.there

    // MARK: The ends

    /// A packet, sent by this Mac, with its far address and port. `nil` stands for "not known", and `.some(nil)` for
    /// "there is none".
    struct Ends: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var bytes: [UInt8]
        var linkType = PcapngLinkType.ethernet
        var address: InternetAddress??
        var port: UInt16??

        init(
            _ name: String,
            _ bytes: [UInt8],
            _ linkType: PcapngLinkType = .ethernet,
            address: InternetAddress??,
            port: UInt16??
        ) {
            testDescription = name
            self.bytes = bytes
            self.linkType = linkType
            self.address = address
            self.port = port
        }
    }

    private static let there4 = InternetAddress.ipv4(198, 51, 100, 20)
    private static let there6 = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0001, low: 0x14)
    private static let tcp4 = Packet.ipv4(6, Packet.tcp())
    private static let wholeFrame = Packet.ethernet(0x0800, tcp4)

    /// An ICMP error about a TCP segment to another address.
    private static let timeExceeded = Packet.icmp(11, 0, [0, 0, 0, 0] + Between.packet(
        6, here.address, .ipv4(203, 0, 113, 9), Between.tcp(1, 443)
    ))

    /// A TCP segment in one IPv4 packet more than is followed in a frame.
    private static let nestedTooDeep = (1 ..< LayerLimits.depth).reduce(tcp4) { inner, _ in Packet.ipv4(4, inner) }

    private static func header(_ next: UInt8) -> [UInt8] {
        Packet.optionsHeader(next: next)
    }

    private static let tooManyHeaders = (0 ... LayerLimits.extensionHeaders).flatMap { _ in header(60) }

    private static func laterFragment(of next: UInt8) -> [UInt8] {
        Packet.fragmentHeader(next: next, offset: 9, hasMore: false) + tcp4
    }

    static let ends: [Ends] = [
        Ends("TCP in IPv4", wholeFrame, address: there4, port: 443),
        Ends("UDP in IPv6", Framed.ipv6(17, Packet.udp([1])), address: there6, port: 53),
        Ends("with no frame around it", tcp4, .raw, address: there4, port: 443),
        // The packet inside is the one whose ends talk; the one around it only takes it there.
        Ends("IPv6 in IPv4", Framed.ipv4(41, Packet.ipv6(17, Packet.udp())), address: there6, port: 53),
        Ends("IPv4 in IPv6", Framed.ipv6(4, tcp4), address: there4, port: 443),
        // Never the packet that an error quotes, which here is one to port 443.
        Ends("an ICMP error", Framed.ipv4(1, timeExceeded), address: there4, port: .some(nil)),
        Ends("an ICMPv6 echo", Framed.ipv6(58, Packet.icmp(128, 0, [0, 1, 0, 2])), address: there6, port: .some(nil)),
        Ends("ARP", Packet.ethernet(0x0806, Packet.arp()), address: .some(nil), port: .some(nil)),
        // Nothing here says whether these have ports.
        Ends("a protocol with no decoder", Framed.ipv4(132, hex("01bb01bb")), address: there4, port: nil),
        Ends("the same with no bytes", Framed.ipv4(132, []), address: there4, port: nil),
        Ends("an encrypted payload", Framed.ipv4(50, hex("01bb01bb 01bb01bb")), address: there4, port: nil),
        Ends("a later fragment", Framed.ipv4(6, Packet.tcp(), fragment: 185), address: there4, port: nil),
        Ends("a first fragment", Framed.ipv4(6, Packet.tcp(), fragment: 0x2000), address: there4, port: 443),
        Ends("a later fragment in IPv6", Framed.ipv6(44, laterFragment(of: 6)), address: there6, port: nil),
        Ends("nothing after the header", Framed.ipv6(59, []), address: there6, port: nil),
        // An inner packet that was not read does not lend its place to the one around it.
        Ends("an inner packet of a wrong version", Framed.ipv4(4, Packet.ipv6(6, [])), address: nil, port: nil),
        Ends("a later fragment with a packet in it", Framed.ipv6(44, laterFragment(of: 41)), address: nil, port: nil),
        Ends("too many packets in one another", Packet.ethernet(0x0800, nestedTooDeep), address: nil, port: nil),
        Ends("too many extension headers", Framed.ipv6(60, tooManyHeaders), address: nil, port: nil),
        // Each extension header by itself, named by the header before it and not there.
        Ends("no Hop-by-Hop header", Framed.ipv6(0, []), address: nil, port: nil),
        Ends("no Routing header", Framed.ipv6(43, []), address: nil, port: nil),
        Ends("no Fragment header", Framed.ipv6(44, []), address: nil, port: nil),
        Ends("no Authentication header", Framed.ipv6(51, []), address: nil, port: nil),
        Ends("no Destination Options header", Framed.ipv6(60, []), address: nil, port: nil),
        Ends("an extension header", Framed.ipv6(60, header(6) + Packet.tcp()), address: there6, port: 443),
        Ends("a frame of another type", Packet.ethernet(0x88CC, tcp4), address: nil, port: nil),
        Ends("a link type with no decoder", hex("02000000") + tcp4, .null, address: nil, port: nil),
        Ends("no bytes", [], address: nil, port: nil),
        // A fault after the ends does not take them away: the row shows them.
        Ends("a wrong IPv4 length", Framed.ipv4(6, Packet.tcp(), totalLength: 9000), address: there4, port: nil),
        Ends("a wrong TCP length", Framed.ipv4(6, Packet.tcp(headerWords: 4)), address: there4, port: 443),
    ]

    @Test(arguments: ends)
    func `the far end is the innermost packet's, or there is none, or it is not known`(_ row: Ends) {
        let packet = FilterPacket(decoding: row.bytes, row.linkType)
        #expect(Self.optional(packet.farAddress) == row.address.map { $0.map { .one($0) } })
        #expect(Self.optional(packet.farPort) == row.port.map { $0.map { .one($0) } })
    }

    private static func optional<Value>(_ fact: Observed<Value>) -> Value? {
        guard case let .known(value) = fact else { return nil }
        return value
    }

    /// The bytes of a frame with TCP in IPv4: 14 of Ethernet, the addresses at 26 and 30, the ports at 34 and 36.
    @Test func `an end whose bytes were not kept is not known`() {
        for count in 0 ... Self.wholeFrame.count {
            let packet = FilterPacket(
                decoding: Array(Self.wholeFrame.prefix(count)), originalLength: Self.wholeFrame.count
            )
            #expect(packet.farAddress.isKnown == (count >= 34), "\(count) bytes")
            #expect(packet.farPort.isKnown == (count >= 38), "\(count) bytes")
            let received = FilterPacket(
                decoding: Array(Self.wholeFrame.prefix(count)), originalLength: Self.wholeFrame.count,
                direction: .inbound
            )
            #expect(received.farAddress.isKnown == (count >= 30), "\(count) bytes")
            #expect(received.farPort.isKnown == (count >= 36), "\(count) bytes")
        }
    }

    /// IPv4 in IPv6: 14 bytes of Ethernet, 40 of the outer header, then the inner one, its addresses at 66 and 70. The
    /// outer header's own addresses, at 22 and 38, are never given for them.
    @Test func `the outer packet's ends are never given for an inner one's`() {
        let frame = Packet.ethernet(0x86DD, Packet.ipv6(4, Self.tcp4))
        for direction in [PcapngPacketFlags.Direction.inbound, .outbound] {
            let end = direction == .inbound ? 70 : 74
            for count in 0 ... frame.count {
                let packet = FilterPacket(
                    decoding: Array(frame.prefix(count)), originalLength: frame.count, direction: direction
                )
                let far = InternetAddress(octets: direction == .inbound ? Packet.source4 : Packet.destination4)
                #expect(Self.optional(packet.farAddress) == (count >= end ? far.map { .one($0) } : nil), "\(count)")
            }
        }
    }

    /// The Source and Destination columns of the packet list are these, and a filter answers about one of them.
    @Test func `the ends of a packet are what the filter reads`() {
        let tree = decode(Between.segment(.here, .there))
        let ends = PacketEnds(of: tree, joinedTo: nil)
        #expect(ends.source == PacketEnds.End(address: .known(Self.here.address), port: .known(Self.here.port)))
        #expect(ends.destination == PacketEnds.End(address: .known(Self.there.address), port: .known(Self.there.port)))
        let sent = FilterPacket(tree, direction: .outbound, connection: nil)
        #expect(sent.farAddress == .known(.one(Self.there.address)))
        #expect(sent.farPort == .known(.one(Self.there.port)))
        let received = FilterPacket(tree, direction: .inbound, connection: nil)
        #expect(received.farAddress == .known(.one(Self.here.address)))
        #expect(received.farPort == .known(.one(Self.here.port)))
        let either = FilterPacket(tree, direction: .notStated, connection: nil)
        #expect(either.farAddress == .known(.either(Self.here.address, Self.there.address)))
        #expect(either.farPort == .known(.either(Self.here.port, Self.there.port)))
    }

    // MARK: The direction

    /// A connection whose far end is this one.
    private static func connection(to far: Endpoint, _ transport: Transport = .tcp) -> FilterConnection {
        SampleConnection.facts {
            $0.transport = transport
            $0.remote = .known(far)
        }
    }

    /// What a recording states of a packet, its connection's far end if it has one, and the direction they give.
    struct Way: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var stated: PcapngPacketFlags.Direction
        var far: Endpoint?
        var direction: Direction?

        init(_ name: String, _ stated: PcapngPacketFlags.Direction, far: Endpoint? = nil, _ direction: Direction?) {
            testDescription = name
            self.stated = stated
            self.far = far
            self.direction = direction
        }
    }

    private static let otherAddress = Endpoint(address: .ipv4(203, 0, 113, 8), port: 443)
    private static let otherPort = Endpoint(address: there.address, port: 444)
    /// `there`, its address written as IPv6.
    private static let mapped = Endpoint(address: .ipv6(high: 0, low: 0xFFFF_CB00_7107), port: 443)

    /// The packet goes from here to there.
    static let ways: [Way] = [
        Way("sent", .outbound, .outbound),
        Way("received", .inbound, .inbound),
        Way("not stated", .notStated, nil),
        Way("both", .undefined, nil),
        // The connection says which of the two is the far end.
        Way("toward the far end", .notStated, far: there, .outbound),
        Way("from the far end", .notStated, far: here, .inbound),
        Way("both, toward the far end", .undefined, far: there, .outbound),
        Way("sent toward the far end", .outbound, far: there, .outbound),
        Way("toward the far end, IPv4-mapped", .notStated, far: mapped, .outbound),
        // Two that contradict each other say nothing.
        Way("sent from the far end", .outbound, far: here, nil),
        Way("received toward the far end", .inbound, far: there, nil),
        // A far end that neither end is says nothing.
        Way("another address", .notStated, far: otherAddress, nil),
        Way("another port", .notStated, far: otherPort, nil),
        Way("sent, another address", .outbound, far: otherAddress, .outbound),
    ]

    @Test(arguments: ways)
    func `the direction is the recording's, else the connection's, and none when they disagree`(_ way: Way) {
        let packet = FilterPacket(
            decoding: Between.segment(.here, .there), direction: way.stated,
            joinedTo: way.far.map { Self.connection(to: $0) }
        )
        #expect(Self.optional(packet.direction) == way.direction)
    }

    @Test func `the connection says which way only when one end alone can be its far one`() {
        let local = InternetAddress.ipv4(127, 0, 0, 1)
        let (client, server) = (Endpoint(address: local, port: 50123), Endpoint(address: local, port: 8080))
        func direction(_ bytes: [UInt8], _ far: Endpoint, kept: Int? = nil) -> Direction? {
            Self.optional(FilterPacket(
                decoding: Array(bytes.prefix(kept ?? bytes.count)), originalLength: bytes.count,
                direction: .notStated, joinedTo: Self.connection(to: far)
            ).direction)
        }
        // Two programs on this Mac: only the ports differ.
        #expect(direction(Between.segment(client, server), server) == .outbound)
        #expect(direction(Between.segment(server, client), server) == .inbound)
        // A later fragment has no ports. Its addresses tell the ends apart when they differ.
        func fragment(_ source: InternetAddress, _ destination: InternetAddress) -> [UInt8] {
            Between.frame(6, source, destination, [UInt8](repeating: 7, count: 40), part: .later)
        }
        #expect(direction(fragment(local, local), server) == nil)
        #expect(direction(fragment(Self.here.address, Self.there.address), .there) == .outbound)
        #expect(direction(fragment(Self.there.address, Self.here.address), .there) == .inbound)
        // One end fits, and the other was not kept: it could be the same address.
        #expect(direction(Between.segment(server, client), server, kept: 30) == nil)
        #expect(direction(Between.segment(.here, .there), .there, kept: 30) == nil)
    }

    // MARK: The rest

    @Test func `the length is the one on the wire`() throws {
        let frame = Self.wholeFrame
        #expect(try answer("length:\(frame.count)", FilterPacket(decoding: frame)) == .yes)
        let start = FilterPacket(decoding: Array(frame.prefix(20)), originalLength: 1514)
        #expect(try answer("length:1514", start) == .yes)
        #expect(try answer("length:20", start) == .no)
        // A file may state less than it holds. The bytes that are there were on the wire.
        #expect(try answer("length:\(frame.count)", FilterPacket(decoding: frame, originalLength: 3)) == .yes)
        #expect(try answer("length:0", FilterPacket(decoding: [])) == .yes)
    }

    @Test(arguments: [
        ("actor:claude-code", FilterAnswer.yes), ("process:node", .yes), ("pid:47102", .yes), ("pid:1", .no),
        ("session:acme-api", .yes), ("host:api.example.com", .yes), ("host:other.example", .no), ("claude", .yes),
        ("has:actor has:process has:pid has:session has:host", .yes),
    ])
    func `who it belongs to and its host are the connection's, and not known without one`(
        text: String,
        expected: FilterAnswer
    ) throws {
        let bytes = Between.segment(.here, .there)
        #expect(try answer(text, FilterPacket(decoding: bytes, joinedTo: Self.connection(to: .there))) == expected)
        #expect(try answer(text, FilterPacket(decoding: bytes)) == .notKnown)
        #expect(try answer("not \(text)", FilterPacket(decoding: bytes)) == .notKnown)
    }

    /// The far end of a connection may stand for another packet's: an ICMP error comes from a router on the way.
    @Test func `the ends are the packet's own, not the connection's`() throws {
        let router = InternetAddress.ipv4(203, 0, 113, 200)
        let error = Packet.icmp(11, 0, hex("00000000") + Between.packet(
            6, Self.here.address, Self.there.address, Between.tcp(Self.here.port, Self.there.port)
        ))
        let packet = FilterPacket(
            decoding: Between.frame(1, router, Self.here.address, error), direction: .inbound,
            joinedTo: Self.connection(to: .there)
        )
        #expect(try answer("address:203.0.113.200 not has:port protocol:icmp not protocol:tcp", packet) == .yes)
        #expect(try answer("address:203.0.113.7", packet) == .no)
        #expect(try answer("actor:claude-code host:api.example.com", packet) == .yes)
    }

    @Test func `nothing of a packet shows when one is printed`() {
        let tree = decode(Between.segment(.here, .there))
        let packet = FilterPacket(tree, direction: .outbound, connection: Self.connection(to: .there))
        let ends = PacketEnds(of: tree, joinedTo: nil)
        #expect("\(packet)" == "<packet facts>")
        #expect(String(reflecting: packet) == "<packet facts>")
        #expect("\(ends)" == "<packet ends>")
        #expect(String(reflecting: ends) == "<packet ends>")
        #expect("\(ends.source)" == "<packet end>")
        #expect(String(reflecting: ends.source) == "<packet end>")
        for value: Any in [packet, ends, ends.source] {
            var dumped = ""
            dump(value, to: &dumped)
            #expect(Mirror(reflecting: value).children.isEmpty)
            #expect(!dumped.contains("443") && !dumped.contains("50123") && !dumped.contains("Claude"))
        }
    }
}
