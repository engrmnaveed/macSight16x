// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a connection's row holds back does not come back through the bytes of its packets: another account's connection
/// names no site (docs/decisions.md #62), and where a browser went is not kept (#98).
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterPacketWithheldTests {
    /// The name in the packets below, which no filter may find.
    private static let site = "secret-site.example"

    /// Another account's connection: the row shows its address and port, and no name.
    private static let anotherAccounts = FilterDestination.shown(
        hostName: .unknown(.notReported),
        address: .known(Endpoint.there.address),
        port: .known(Endpoint.there.port)
    )

    private static func joined(_ destination: FilterDestination, _ kind: NamedBytes) -> FilterPacket {
        FilterPacket(
            decoding: Between.segment(.here, .there, kind.naming(site)),
            joinedTo: SampleConnection.facts(destination: destination)
        )
    }

    /// Without this the tests below would hold of bytes that name nothing.
    @Test(arguments: NamedBytes.allCases)
    func `the bytes do name the site`(_ kind: NamedBytes) {
        #expect(NamedBytes.name(in: kind.naming(Self.site)) == Self.site)
    }

    private static let asksForTheName = [
        "host:\(site)", "host:*.example", "host:\"\(site)\"", site, "secret", "has:host", "not host:\(site)",
        "not \(site)",
    ]

    @Test(arguments: NamedBytes.allCases)
    func `another account's packet does not name the site its bytes name`(_ kind: NamedBytes) throws {
        let packet = Self.joined(Self.anotherAccounts, kind)
        #expect(packet.hostName == .unknown(.notReported))
        for text in Self.asksForTheName {
            #expect(try answer(text, packet) == .notKnown, "\(text)")
        }
        // Its address is shown: decision #62 holds back the name alone.
        #expect(try answer("address:203.0.113.7 port:443 protocol:ipv4", packet) == .yes)
    }

    @Test(arguments: NamedBytes.allCases)
    func `a browser's packet says nothing of where it went, though its bytes do`(_ kind: NamedBytes) throws {
        let packet = Self.joined(.notKept, kind)
        for fact in [packet.hostName.isKnown, packet.farAddress.isKnown, packet.farPort.isKnown] {
            #expect(!fact)
        }
        let asksWhere = [
            "address:203.0.113.7", "address:0.0.0.0/0", "address:::/0", "address:192.0.2.10", "port:443", "port:>0",
            "has:address", "has:port", "protocol:ipv4", "protocol:ipv6", "protocol:icmp", "protocol:icmpv6",
            // The one goes to one place alone, the other over one family alone.
            "protocol:mdns", "protocol:dhcp",
        ]
        for text in Self.asksForTheName + asksWhere + asksWhere.map({ "not \($0)" }) {
            #expect(try answer(text, packet) == .notKnown, "\(text)")
        }
        // What tells nothing of where is still known.
        #expect(try answer("actor:claude-code protocol:tcp dir:out has:length", packet) == .yes)
    }

    /// The Source and Destination columns take their ends from here, so they hold back what the filter does.
    @Test func `the ends of a browser's packet are not known, this Mac's included`() {
        let tree = decode(Between.segment(.here, .there))
        let browsers = SampleConnection.facts(destination: .notKept)
        let ends = PacketEnds(of: tree, joinedTo: browsers)
        for end in [ends.source, ends.destination] {
            #expect(end == PacketEnds.End(address: .unknown(.notReported), port: .unknown(.notReported)))
        }
        // With no direction either, the far end is not given as one of the two.
        let packet = FilterPacket(tree, direction: .notStated, connection: browsers)
        #expect(!packet.farAddress.isKnown && !packet.farPort.isKnown && !packet.direction.isKnown)
    }

    /// Each fact is held back when the connection lacks it, whatever the caller's reason was.
    @Test func `a packet shows an address or a port only when its connection does`() throws {
        func packet(_ address: Observed<InternetAddress>, _ port: Observed<UInt16>) -> FilterPacket {
            FilterPacket(decoding: Between.segment(.here, .there), joinedTo: SampleConnection.facts(
                destination: .shown(hostName: .unknown(.notCovered), address: address, port: port)
            ))
        }
        let noPort = packet(.known(Endpoint.there.address), .unknown(.notCovered))
        #expect(noPort.farAddress == .known(.one(Endpoint.there.address)))
        #expect(noPort.farPort == .unknown(.notCovered))
        #expect(try answer("protocol:ipv4", noPort) == .yes)
        let noAddress = packet(.unknown(.notCovered), .known(443))
        #expect(noAddress.farAddress == .unknown(.notCovered))
        #expect(noAddress.farPort == .known(.one(443)))
        #expect(try answer("protocol:ipv4", noAddress) == .notKnown)
    }

    // MARK: What is known not to be there

    /// The start of the DHCP message a Mac sends to ask for an address (RFC 2131 §2, RFC 2132 §9.6), whole.
    private static let dhcp = hex("01010600 11223344 00000000") + [UInt8](repeating: 0, count: 16)
        + hex("0200 5e10 0001") + [UInt8](repeating: 0, count: 10 + 64 + 128) + hex("63825363 350101 ff")

    /// Two packets of a browser that a filter could only tell apart by where they went.
    struct Pair: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var transport: Transport
        var first: [UInt8]
        var second: [UInt8]
    }

    /// What an IP packet says it carries, and the header of that.
    private typealias Carried = (number: UInt8, header: [UInt8])

    /// A frame with IPv6 and no data, and one with IPv4 and twenty bytes of it, which are as long as each other.
    private static func families(_ name: String, _ transport: Transport, ipv6: Carried, ipv4: Carried) -> Pair {
        let (here6, there6) = (InternetAddress.ipv6(high: 1, low: 2), InternetAddress.ipv6(high: 1, low: 3))
        let data = [UInt8](repeating: 7, count: 20)
        return Pair(
            testDescription: name, transport: transport,
            first: Between.frame(ipv6.number, here6, there6, ipv6.header),
            second: Between.frame(ipv4.number, Endpoint.here.address, Endpoint.there.address, ipv4.header + data)
        )
    }

    /// Frames with the same datagram, one to a port that tells what it carries and one to a port that does not.
    private static func ports(_ name: String, _ port: UInt16, _ payload: [UInt8]) -> Pair {
        func datagram(_ port: UInt16) -> [UInt8] {
            Between.frame(17, Endpoint.here.address, Endpoint.there.address, Between.udp(port, port, payload))
        }
        return Pair(testDescription: name, transport: .udp, first: datagram(port), second: datagram(50000))
    }

    private static let pairs = [
        families("a segment with no data", .tcp, ipv6: (6, Between.tcp(1, 443)), ipv4: (6, Between.tcp(1, 443))),
        // An echo request is type 128 in ICMPv6 and type 8 in ICMP.
        families(
            "an echo with no data", .other,
            ipv6: (58, Packet.icmp(128, 0, [0, 1, 0, 2])), ipv4: (1, Packet.icmp(8, 0, [0, 1, 0, 2]))
        ),
        // The decoder of one of these must not tell it by what else it then knows not to be there.
        ports("a DHCP server's port", 67, dhcp),
        ports("a DHCP client's port", 68, dhcp),
        ports("the port of mDNS", 5353, hex("0000 0000 0000 0000 0000 0000")),
    ]

    /// `length:74 protocol:tcp not protocol:tls` would tell IPv6 from IPv4, were a packet that was read to its end to
    /// say that nothing else is in it.
    @Test(arguments: pairs)
    func `what is not in a browser's packet does not tell where it went`(_ pair: Pair) throws {
        try Self.expectNoDifference(pair, joinedTo: .notKept)
    }

    /// Two packets of connections that show the same give every question about a protocol the same answer.
    private static func expectNoDifference(_ pair: Pair, joinedTo destination: FilterDestination) throws {
        #expect(pair.first.count == pair.second.count)
        let connection = SampleConnection.facts(destination: destination) { $0.transport = pair.transport }
        let first = FilterPacket(decoding: pair.first, joinedTo: connection)
        let second = FilterPacket(decoding: pair.second, joinedTo: connection)
        for value in FilterProtocol.allCases {
            #expect(first.uses(value) == second.uses(value), "\(value)")
            for text in ["protocol:\(value.rawValue)", "not protocol:\(value.rawValue)"] {
                let filter = "length:\(pair.first.count) \(text)"
                #expect(try answer(filter, first) == answer(filter, second), "\(filter)")
            }
        }
    }

    // MARK: Any filter

    /// Where a packet went: the family, both ends, and the name in its bytes. Its length is the same for all of them.
    private struct Whereabouts {
        let source: Endpoint
        let destination: Endpoint
        let host: String

        init(_ world: inout SmallWorld) {
            let family = world.random.pick(InternetAddress.Family.allCases)
            source = world.end(family)
            let end = world.end(family)
            destination = Endpoint(address: end.address, port: world.random.chance(30) ? 67 : end.port)
            host = world.random.pick(["a.example", "b.example", "aab.examp"])
        }

        /// A frame of a TCP segment, a datagram or an echo, with a name in its data. Without one, a datagram has a DHCP
        /// message, which only the port tells, and the others have no data where IPv6 has it.
        func frame(_ transport: Transport, _ kind: NamedBytes?) -> [UInt8] {
            let isIPv4 = source.address.family == .ipv4
            let named = kind?.naming(host) ?? (transport == .udp ? FilterPacketWithheldTests.dhcp : [])
            let payload = named + [UInt8](repeating: 0, count: isIPv4 ? 20 : 0)
            let (number, inside): (UInt8, [UInt8]) = switch transport {
            case .tcp: (6, Between.tcp(source.port, destination.port, payload))
            case .udp: (17, Between.udp(source.port, destination.port, payload))
            case .other: isIPv4 ? (1, Packet.icmp(8, 0, payload)) : (58, Packet.icmp(128, 0, payload))
            }
            return Between.frame(number, source.address, destination.address, inside)
        }
    }

    /// The seeded filters know no `length:`, which only a packet has, so each is also joined to one.
    private static func evaluators(_ node: FilterNode, _ frame: [UInt8]) -> [FilterEvaluator] {
        [node, .any([node, .term(.length(FilterComparison(.equal, UInt64(frame.count))))])].map {
            FilterEvaluator(Filter(subject: .packets, root: $0))
        }
    }

    @Test func `no filter's count over a browser's packet differs with where it went`() {
        var told = 0
        for seed in UInt64(0) ..< 30000 {
            var world = SmallWorld(random: SeededGenerator(state: seed))
            let node = world.node(depth: 0)
            let transport = world.random.pick(Transport.allCases)
            let kind = world.random.pick([NamedBytes.tls, .http, nil])
            let direction = world.random.pick(PcapngPacketFlags.Direction.allCases)
            let trips = (0 ..< 2).map { _ in Whereabouts(&world) }
            func counts(_ isKept: Bool) -> [[FilterCount]] {
                trips.map { trip in
                    let frame = trip.frame(transport, kind)
                    let connection = SampleConnection.facts(destination: isKept ? nil : .notKept) {
                        $0.transport = transport
                        $0.hostName = .known(ObservedHostName(name: ObservedString(trip.host), source: .flow))
                        $0.remote = .known(trip.destination)
                    }
                    let packet = FilterPacket(decoding: frame, direction: direction, joinedTo: connection)
                    return Self.evaluators(node, frame).map { $0.count([packet]) }
                }
            }
            let hidden = counts(false)
            #expect(hidden[0] == hidden[1], "seed \(seed)")
            let shown = counts(true)
            told += shown[0] == shown[1] ? 0 : 1
        }
        // Were the row to show where it went, many would.
        #expect(told > 1000)
    }

    /// What a packet carries is not searched. Two packets of one connection that differ only in what a request asks for
    /// and the credential it sends give every filter the same answer, and so do two whose bytes name another host.
    @Test func `no filter finds anything in what a packet carries`() throws {
        let connection = SampleConnection.facts(destination: Self.anotherAccounts)
        for kind in NamedBytes.allCases {
            let payloads = [
                kind.naming("a.example", secret: "aaaabbbb"), kind.naming("b.example", secret: "bbbbaaaa"),
            ]
            let packets = payloads.map {
                FilterPacket(decoding: Between.segment(.here, .there, $0), joinedTo: connection)
            }
            for seed in UInt64(0) ..< 10000 {
                var world = SmallWorld(random: SeededGenerator(state: seed))
                let evaluator = FilterEvaluator(Filter(subject: .packets, root: world.node(depth: 0)))
                #expect(evaluator.answer(for: packets[0]) == evaluator.answer(for: packets[1]), "seed \(seed)")
            }
        }
        let request = Between.segment(.here, .there, NamedBytes.http.naming("a.example", secret: "aaaabbbb"))
        for packet in [FilterPacket(decoding: request, joinedTo: connection), FilterPacket(decoding: request)] {
            for word in ["aaaabbbb", "Bearer", "GET", "Authorization", "\"HTTP/1.1\""] {
                #expect(try answer(word, packet) == .notKnown, "\(word)")
            }
        }
    }

    /// Joined to no connection, a packet could name itself only by a claim in its bytes, and a filter takes none yet.
    @Test(arguments: NamedBytes.allCases)
    func `a packet joined to no connection has no host yet`(_ kind: NamedBytes) throws {
        let packet = FilterPacket(decoding: Between.segment(.here, .there, kind.naming(Self.site)))
        #expect(!packet.hostName.isKnown)
        #expect(try answer("host:\(Self.site)", packet) == .notKnown)
        #expect(try answer("address:203.0.113.7 port:443", packet) == .yes)
    }
}

/// A row that holds back the address or the port, and shows the other.
extension FilterPacketWithheldTests {
    private static func destination(
        address: Observed<InternetAddress> = .known(Endpoint.there.address),
        port: Observed<UInt16>
    ) -> FilterDestination {
        .shown(hostName: .unknown(.notCovered), address: address, port: port)
    }

    /// A protocol whose decoder is chosen by the port would tell it.
    @Test(arguments: pairs.filter { $0.transport == .udp })
    func `what a packet carries does not tell a port that is held back`(_ pair: Pair) throws {
        try Self.expectNoDifference(pair, joinedTo: Self.destination(port: .unknown(.notCovered)))
    }

    /// The two packets go to one port.
    @Test(arguments: pairs.filter { $0.transport != .udp })
    func `what a packet carries does not tell an address that is held back`(_ pair: Pair) throws {
        try Self.expectNoDifference(pair, joinedTo: Self.destination(address: .unknown(.notCovered), port: .known(443)))
    }

    /// Of all the protocols only DHCP is known by the port, so it is the only one that is held back with it. It goes to
    /// one place alone, so it is held back with the address too.
    @Test(arguments: [67, 68] as [UInt16])
    func `a DHCP message is one only when the row shows its address and its port`(_ port: UInt16) throws {
        let frame = Self.ports("a DHCP message", port, Self.dhcp).first
        func packet(joinedTo destination: FilterDestination) -> FilterPacket {
            FilterPacket(
                decoding: frame,
                joinedTo: SampleConnection.facts(destination: destination) { $0.transport = .udp }
            )
        }
        let shown = packet(joinedTo: Self.destination(port: .known(port)))
        #expect(try answer("protocol:dhcp protocol:ipv4 protocol:udp not protocol:quic", shown) == .yes)
        let noPort = packet(joinedTo: Self.destination(port: .unknown(.notCovered)))
        #expect(try answer("protocol:ipv4 protocol:udp not protocol:tcp", noPort) == .yes)
        let noAddress = packet(joinedTo: Self.destination(address: .unknown(.notCovered), port: .known(port)))
        #expect(try answer("protocol:udp not protocol:tcp", noAddress) == .yes)
        for text in ["protocol:dhcp", "not protocol:dhcp", "protocol:quic", "not protocol:quic"] {
            #expect(try answer(text, noPort) == .notKnown, "\(text)")
            #expect(try answer(text, noAddress) == .notKnown, "\(text)")
        }
    }

    /// HTTP is known by its bytes, on any port, so it tells none and is not held back.
    @Test func `an HTTP message is one whatever the row shows of its port`() throws {
        for port in [80, 443, 50000] as [UInt16] {
            let there = Endpoint(address: Endpoint.there.address, port: port)
            let frame = Between.segment(.here, there, NamedBytes.http.naming(Self.site))
            let destinations = [
                Self.destination(port: .known(port)),
                Self.destination(port: .unknown(.notCovered)),
                .notKept,
            ]
            for destination in destinations {
                let packet = FilterPacket(decoding: frame, joinedTo: SampleConnection.facts(destination: destination))
                #expect(try answer("protocol:http", packet) == .yes)
                // That it was read to its end is told only when the row holds nothing back.
                let isWhole = destination == destinations[0]
                #expect(try answer("protocol:tls", packet) == (isWhole ? .no : .notKnown))
            }
        }
    }
}
