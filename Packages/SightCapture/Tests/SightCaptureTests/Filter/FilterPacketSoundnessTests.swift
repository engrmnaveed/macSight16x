// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// From a packet as it truly was, through the bytes a recording kept of it and the connection it was joined to, to the
/// answer: whatever was cut off, split, encrypted or held back, an answer of yes or no is the one the truth gives.
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterPacketSoundnessTests {
    @Test func `what a recording kept never gives an answer the packet itself does not`() {
        var counts = FilterCount()
        for seed in UInt64(0) ..< 60000 {
            var world = SmallWorld(random: SeededGenerator(state: seed))
            let node = world.node(depth: 0)
            let packet = TruePacket(&world)
            let seen = packet.seen(&world)
            let found = FilterEvaluator(Filter(subject: .packets, root: node)).answer(for: seen)
            #expect(found == .notKnown || found == FilterAnswer(PlainReading.holds(node, packet.truth)), "seed \(seed)")
            guard case let .packet(length) = seen.kind else {
                Issue.record("a packet is a packet")
                continue
            }
            #expect(length == .known(UInt64(packet.bytes.count)), "seed \(seed)")
            counts.add(found)
        }
        // Each answer is common, so the property is not kept by never answering.
        #expect(counts.matching > 6000)
        #expect(counts.notMatching > 6000)
        #expect(counts.notKnown > 6000)
    }
}

/// A packet, and every fact of it that a filter can ask about.
private struct TruePacket {
    /// What the innermost IP packet carries.
    private enum Inside: CaseIterable {
        case tcp, udp, echo, icmpError
        /// An HTTP request, and perhaps other data after it in the same segment.
        case request
        /// A DHCP message to the port of a server.
        case dhcp
        /// A protocol with ports that no decoder reads.
        case unread
        /// TCP that only its two ends can read.
        case encrypted
    }

    private(set) var truth: SettableRecord
    /// The whole packet, as it was on the wire.
    private(set) var bytes: [UInt8]
    private let linkType: PcapngLinkType
    private let transport: Transport
    private let far: Endpoint

    init(_ world: inout SmallWorld) {
        truth = world.packetLike()
        truth.protocols = Dictionary(uniqueKeysWithValues: FilterProtocol.allCases.map { ($0, false) })
        let family = world.random.pick(InternetAddress.Family.allCases)
        let source = world.end(family)
        var destination = world.end(family)
        let inside = world.random.pick([Inside.tcp, .tcp, .udp, .udp] + Inside.allCases)
        if inside == .dhcp {
            destination.port = 67
        }
        far = truth.direction == .known(.outbound) ? destination : source
        truth.farAddress = .known(.one(far.address))
        transport = [.tcp: .tcp, .request: .tcp, .udp: .udp, .dhcp: .udp][inside] ?? .other
        let carried = Self.carried(inside, from: source, to: destination, &truth, &world)
        truth.farPort = .known([.echo, .icmpError].contains(inside) ? nil : .one(far.port))
        let part = world.random.pick([Between.Part.whole, .whole, .whole] + Between.Part.allCases)
        bytes = Between.packet(carried.number, source.address, destination.address, carried.bytes, part: part)
        truth.protocols[family == .ipv4 ? .ipv4 : .ipv6] = true

        // Sometimes other packets take it there, each between two ends of its own.
        var outermost = family
        while world.random.chance(20) {
            let outer = world.random.pick(InternetAddress.Family.allCases)
            bytes = Between.packet(
                outermost == .ipv4 ? 4 : 41, world.end(outer).address, world.end(outer).address, bytes
            )
            truth.protocols[outer == .ipv4 ? .ipv4 : .ipv6] = true
            outermost = outer
        }
        if world.random.chance(70) {
            linkType = .ethernet
            bytes = Packet.ethernet(outermost == .ipv4 ? 0x0800 : 0x86DD, bytes)
            truth.protocols[.ethernet] = true
        } else {
            linkType = .raw
        }
    }

    private static func carried(
        _ inside: Inside,
        from source: Endpoint,
        to destination: Endpoint,
        _ truth: inout SettableRecord,
        _ world: inout SmallWorld
    ) -> (number: UInt8, bytes: [UInt8]) {
        // What data there is may be of any protocol the transport can carry, and nothing in it says which.
        var data: [UInt8] = []
        if world.random.chance(50) {
            data = (0 ... world.random.below(40)).map { _ in UInt8(world.random.below(256)) }
            let over: [FilterProtocol] = [.dns, .tls, .http] + (inside == .udp ? [.mdns, .dhcp, .quic] : [])
            truth.protocols[world.random.pick(over)] = world.random.chance(70)
        }
        let isIPv4 = source.address.family == .ipv4
        switch inside {
        case .tcp:
            truth.protocols[.tcp] = true
            return (6, Between.tcp(source.port, destination.port, data))
        case .udp:
            truth.protocols[.udp] = true
            return (17, Between.udp(source.port, destination.port, data))
        case .request:
            truth.protocols[.tcp] = true
            truth.protocols[.http] = true
            return (6, Between.tcp(source.port, destination.port, Packet.http("GET / HTTP/1.1") + data))
        case .dhcp:
            truth.protocols = truth.protocols.mapValues { _ in false }
            truth.protocols[.udp] = true
            truth.protocols[.dhcp] = true
            return (17, Between.udp(source.port, destination.port, Packet.dhcp([255])))
        case .echo:
            truth.protocols[isIPv4 ? .icmp : .icmpv6] = true
            return (isIPv4 ? 1 : 58, Packet.icmp(isIPv4 ? 8 : 128, 0, hex("00010002") + data))
        case .icmpError:
            truth.protocols = truth.protocols.mapValues { _ in false }
            truth.protocols[isIPv4 ? .icmp : .icmpv6] = true
            let quoted = Between.packet(17, destination.address, source.address, Between.udp(1, 443, data))
            return (isIPv4 ? 1 : 58, Packet.icmp(isIPv4 ? 3 : 1, 3, hex("00000000") + quoted))
        case .unread:
            return (132, Packet.u16(Int(source.port)) + Packet.u16(Int(destination.port)) + data)
        case .encrypted:
            truth.protocols[.tcp] = true
            return (50, hex("01020304 00000001") + Between.tcp(source.port, destination.port, data).reversed())
        }
    }

    /// What a filter reads of it: perhaps only its first bytes, perhaps with no direction, and joined to a connection
    /// that may hold some facts back or to none.
    func seen(_ world: inout SmallWorld) -> FilterPacket {
        let kept = world.random.chance(30) ? world.random.below(bytes.count + 1) : bytes.count
        let stated: PcapngPacketFlags.Direction = world.random.chance(40)
            ? world.random.pick([.notStated, .undefined])
            : truth.direction == .known(.outbound) ? .outbound : .inbound
        return FilterPacket(
            decoding: Array(bytes.prefix(kept)), linkType, originalLength: bytes.count, direction: stated,
            joinedTo: world.random.chance(70) ? connection(&world) : nil
        )
    }

    private func connection(_ world: inout SmallWorld) -> FilterConnection {
        let told = world.hidingSome(of: truth)
        let destination: FilterDestination = world.random.chance(20) ? .notKept : .shown(
            hostName: told.hostName,
            address: world.random.chance(80) ? .known(far.address) : .unknown(.notReported),
            port: world.random.chance(80) ? .known(transport == .other ? 0 : far.port) : .unknown(.notReported)
        )
        var connection = SampleConnection.facts(destination: destination) { $0.transport = transport }
        connection.actor = told.actor
        connection.processName = told.processName
        connection.pid = told.pid
        connection.session = told.session
        return connection
    }
}
