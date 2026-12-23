// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// Random flows and facts near a random table's own names, addresses and limits, so that every signal is met and
/// missed.
enum RandomFlow {
    static func actor(_ random: inout TableRandom) -> FlowActor {
        // Three of the four are apps a random policy may give a scope.
        let last = random.below(4)
        let app = try! AppSignature(team: "EXAMPLETM\(last)", signingIdentifier: "com.example.a\(last)")
        return switch random.below(10) {
        case 0: .app(signature: app)
        case 1: .possibleAgent(signature: random.chance(3) ? nil : app)
        case 2: .system(strength: random.chance(2) ? .observed : .incomplete)
        case 3: random.pick([.program, .notKnown, .app(signature: nil)])
        default: .session(try! FlowActor.Session(
                root: RandomInputs.root(&random),
                kind: random.chance(3) ? .bot : .agent,
                chain: .none,
                project: .unknown(.notReported)
            ))
        }
    }

    static func name(_ random: inout TableRandom) -> ObservedHostName {
        let text = switch random.below(14) {
        case 0: "Host_\(random.below(9))"
        case 1: "not a name"
        case 2: "localhost"
        case 3: RandomInputs.name(&random).uppercased() + "."
        case 4: "example"
        case 5: RandomInputs.lengthened(RandomInputs.shortest, &random)
        case 6: RandomInputs.lengthened(RandomInputs.name(&random), &random)
        default: RandomInputs.name(&random)
        }
        return Fixture.name(text, random.pick([.flow, .flow, .dnsAnswer, .tlsClientHello]))
    }

    static func remote(_ random: inout TableRandom) -> Observed<Endpoint> {
        let address: InternetAddress
        switch random.below(12) {
        case 0: return .unknown(.notReported)
        case 1: address = random.pick(["127.0.0.1", "::1", "::ffff:127.0.0.1", "0.0.0.0", "::"].map(Address.any))
        case 2:
            // The NAT64 form of an IPv4 address that a block may hold.
            address = .ipv6(high: 0x0064_FF9B_0000_0000, low: 0xC633_6400 | UInt64(random.below(256)))
        default: address = RandomInputs.address(&random)
        }
        let port = random.pick([443, 443, 80, 22, 0, UInt16(random.below(65536))])
        return .known(Endpoint(address: address, port: port))
    }

    static func flow(_ random: inout TableRandom) -> FlowKey {
        let names = (0 ..< random.below(4)).map { _ in name(&random) }
        return FlowKey(
            actor: actor(&random),
            destination: FlowDestination(
                names: names,
                remote: remote(&random),
                direction: random.pick([
                    .known(.outbound), .known(.outbound), .known(.outbound), .known(.inbound), .unknown(.notReported),
                ])
            ),
            transport: random.pick([.tcp, .udp]),
            // Drawn for any actor: only an app's own flow may be read by it.
            historyIsNotKept: random.chance(4),
            isOtherAccount: false
        )
    }

    static func facts(_ random: inout TableRandom) -> SignalFacts {
        func perhaps<Value>(_ value: Value) -> Observed<Value> {
            random.chance(5) ? .unknown(.notReported) : .known(value)
        }
        let bytes = random.pick([0, 1, 9_999_999, 10_000_000, 10_000_001, random.next(), random.next() >> 40, .max])
        let devices = random.pick([0, 9, 10, 11, random.below(300)])
        let isLocked = random.chance(4)
        let idle = random.pick([Duration.zero, .seconds(600), .milliseconds(600_001), .seconds(random.below(2000))])
        return SignalFacts(
            sentBytes: perhaps(bytes),
            localDevicesInLastMinute: perhaps(devices),
            screenIsLocked: perhaps(isLocked),
            idleTime: perhaps(idle)
        )
    }
}
