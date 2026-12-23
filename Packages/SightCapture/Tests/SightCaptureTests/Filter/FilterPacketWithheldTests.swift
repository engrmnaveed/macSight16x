// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// What a connection's row holds back does not come back through the bytes of its packets: another account's connection
/// names no site (docs/decisions.md #62), and where a browser went is not kept (#98).
@Suite(.timeLimit(.minutes(3)))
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

    // MARK: Any filter

    /// Where a packet went: the family, both ends, and the name in its bytes. Its length is the same for all of them.
    private struct Whereabouts {
        let source: Endpoint
        let destination: Endpoint
        let host: String

        init(_ world: inout SmallWorld) {
            let family = world.random.pick(InternetAddress.Family.allCases)
            source = world.end(family)
            destination = world.end(family)
            host = world.random.pick(["a.example", "b.example", "aab.examp"])
        }

        /// A frame of a TCP segment, a datagram or an echo.
        func frame(_ transport: Transport, _ kind: NamedBytes) -> [UInt8] {
            let isIPv4 = source.address.family == .ipv4
            let payload = kind.naming(host) + [UInt8](repeating: 0, count: isIPv4 ? 20 : 0)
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
            let kind = world.random.pick(NamedBytes.allCases)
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

    /// Joined to no connection, a packet could name itself only by a claim in its bytes, and no decoder reads one yet.
    @Test(arguments: NamedBytes.allCases)
    func `a packet joined to no connection has no host yet`(_ kind: NamedBytes) throws {
        let packet = FilterPacket(decoding: Between.segment(.here, .there, kind.naming(Self.site)))
        #expect(!packet.hostName.isKnown)
        #expect(try answer("host:\(Self.site)", packet) == .notKnown)
        #expect(try answer("address:203.0.113.7 port:443", packet) == .yes)
    }
}
