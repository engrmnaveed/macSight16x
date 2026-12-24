// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A seeded generator, so that a failing world can be made again from its seed.
struct SeededGenerator: RandomNumberGenerator, Equatable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// The two keys over generated attributions and far ends, held to a plain statement of their rules. Every address is
/// from the documentation ranges, loopback or the unspecified addresses, in both families and IPv4-mapped; nothing is
/// read from this Mac.
@Suite("Keys over generated worlds")
struct FlowKeyPropertyTests {
    static let seeds: [UInt64] = Array(0 ..< 200)

    /// What an actor's identity is, stated plainly: two attributions name one actor exactly when these are equal. Text
    /// is compared by its bytes, never as Swift compares text, which calls two Unicode forms of one name equal.
    enum Identity: Hashable {
        case agent([UInt8])
        case app([UInt8], Bool)
        case program([UInt8], Bool)
        case system
        case notKnown(UnknownReason)

        init(_ actor: AttributedActor) {
            switch actor {
            case let .session(root): self = .agent(Array(root.agent.rawValue.utf8))
            case let .app(path): self = .app(Array(path.untrusted.utf8), path.isTruncated)
            case let .program(path): self = .program(Array(path.untrusted.utf8), path.isTruncated)
            case .system: self = .system
            case let .notKnown(reason): self = .notKnown(reason)
            }
        }
    }

    @Test(arguments: seeds)
    func `two attributions give one key exactly when they name one actor`(_ seed: UInt64) throws {
        var random = SeededGenerator(seed: seed)
        let actors = (0 ..< 60).map { _ in Self.actor(&random) }
        for first in actors {
            let key = ActorKey(of: first)
            let read = try ActorKey(kind: key.kind, payload: key.payload, isTruncated: key.isTruncated)
            #expect(read == key, "seed \(seed)")
            let actor = FlowActor(of: first, sessionKind: Bool.random(using: &random) ? .bot : nil)
            #expect(actor.kind.fits(key.kind), "seed \(seed)")
            _ = try FlowActor(key: actor.key, kind: actor.kind, fallbackName: actor.fallbackName)
            for second in actors {
                #expect((ActorKey(of: second) == key) == (Identity(second) == Identity(first)), "seed \(seed)")
            }
        }
    }

    @Test(arguments: seeds)
    func `the far end's key is the plain rule, held to the address classes, and reads back`(_ seed: UInt64) throws {
        var random = SeededGenerator(seed: seed)
        for _ in 0 ..< 100 {
            let remote = Self.fact(Self.endpoint(&random), &random)
            let local = Self.fact(Self.endpoint(&random), &random)
            let direction = Self.fact(Bool.random(using: &random) ? Direction.outbound : .inbound, &random)
            let isInferred = Bool.random(using: &random)
            let key = DestinationKey.farEnd(
                remote: remote, local: local, direction: direction, directionIsInferred: isInferred
            )
            let plain = Self.plainRule(remote: remote, local: local, direction: direction, isInferred: isInferred)
            #expect(key == plain, "seed \(seed)")
            guard case let .known(made) = key else { continue }
            #expect(try DestinationKey(bytes: made.bytes) == made, "seed \(seed)")
            if made.kind == .address {
                let read = InternetAddress(octets: made.payload)?.ipv4MappedAsIPv4
                #expect(made.payload.count == 4 || read?.family == .ipv6, "an address keys in one form only")
            }
            if case let .known(far) = remote, case let .known(way) = direction {
                #expect((made.kind == .thisMac) == far.address.addressClass.isThisMac(asFarEndOf: way), "seed \(seed)")
            }
        }
    }

    /// The far end's key, stated plainly.
    static func plainRule(
        remote: FlowFact<Endpoint>,
        local: FlowFact<Endpoint>,
        direction: FlowFact<Direction>,
        isInferred: Bool
    ) -> FlowFact<DestinationKey> {
        switch (remote, direction) {
        case (.unknown(.notKept), _):
            return .known(.notKept)
        case let (.unknown(code), _):
            return .unknown(code)
        case let (.known(far), .known(.outbound)) where [.thisMacOnly, .unspecified].contains(far.address.addressClass):
            guard isInferred, (49152 ... 65535).contains(far.port), case let .known(near) = local,
                  (1 ... 49151).contains(near.port)
            else { return .known(.thisMac(port: far.port)) }
            return .known(.thisMac(port: near.port))
        case let (.known(far), .known(.inbound)) where far.address.addressClass == .thisMacOnly:
            switch local {
            case let .known(near): return .known(.thisMac(port: near.port))
            case let .unknown(code): return .unknown(code)
            }
        case let (.known(far), _):
            let octets = far.address.octets
            let mapped = octets.count == 16 && octets.prefix(10).allSatisfy { $0 == 0 } && octets[10] == 0xFF
                && octets[11] == 0xFF
            return .known(.address(InternetAddress(octets: mapped ? Array(octets.suffix(4)) : octets)!))
        }
    }

    static func endpoint(_ random: inout SeededGenerator) -> Endpoint {
        Fixture.endpoint(address(&random), UInt16.random(in: 0 ... .max, using: &random))
    }

    static func fact<Value>(_ value: Value, _ random: inout SeededGenerator) -> FlowFact<Value> {
        switch Int.random(in: 0 ..< 10, using: &random) {
        case 0: .unknown(.notReported)
        case 1: .unknown(.notCovered)
        case 2: .unknown(.notKept)
        default: .known(value)
        }
    }

    /// An IPv4 address: from the documentation ranges, loopback, or the unspecified address.
    static func fourBytes(_ random: inout SeededGenerator) -> InternetAddress {
        let host = UInt8.random(in: 0 ... 255, using: &random)
        return switch Int.random(in: 0 ..< 5, using: &random) {
        case 0: .ipv4(192, 0, 2, host)
        case 1: .ipv4(198, 51, 100, host)
        case 2: .ipv4(203, 0, 113, host)
        case 3: .ipv4(127, UInt8.random(in: 0 ... 255, using: &random), 0, host)
        default: .ipv4(0, 0, 0, 0)
        }
    }

    /// An address of either family: an IPv4 one as it is or IPv4-mapped, or an IPv6 one from 2001:db8::/32, loopback
    /// or the unspecified address.
    static func address(_ random: inout SeededGenerator) -> InternetAddress {
        let four = fourBytes(&random)
        switch Int.random(in: 0 ..< 6, using: &random) {
        case 0:
            let bytes = four.octets.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            return .ipv6(high: 0, low: 0xFFFF_0000_0000 | bytes)
        case 1:
            return .ipv6(high: 0x2001_0DB8_0000_0000 | (random.next() & 0xFFFF_FFFF), low: random.next())
        case 2:
            return .ipv6(high: 0, low: 1)
        case 3:
            return .ipv6(high: 0, low: 0)
        default:
            return four
        }
    }

    static func actor(_ random: inout SeededGenerator) -> AttributedActor {
        let paths = [
            "/Applications/Example Editor.app", "/Applications/Example Mail.app", "/opt/example/bin/example-tool",
            "/usr/local/bin/example", "/opt/example/bin/", "/" + String(repeating: "x", count: 4095),
            "/" + String(repeating: "x", count: 5000), "/" + String(repeating: "é", count: 2100),
            "/Applications/\u{E9}xample.app", "/Applications/e\u{301}xample.app",
        ]
        let keys = ["example-agent", "other-agent", "e\u{301}xample", "\u{E9}xample"]
        switch Int.random(in: 0 ..< 5, using: &random) {
        case 0:
            let root = SessionRoot(
                process: ProcessKey(pid: Int32.random(in: 1 ... 9999, using: &random), startMicroseconds: 1),
                agent: AgentKey(rawValue: keys.randomElement(using: &random)!),
                rule: Bool.random(using: &random) ? .codeSignature : .executablePath
            )
            return .session(root)
        case 1:
            return .app(bundlePath: ObservedString(paths.randomElement(using: &random)!))
        case 2:
            return .program(path: ObservedString(paths.randomElement(using: &random)!))
        case 3:
            return .system
        default:
            return .notKnown(Bool.random(using: &random) ? .notCovered : .notReported)
        }
    }
}
