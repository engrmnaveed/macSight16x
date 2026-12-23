// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// From a connection as it truly was, through what a provider saw of it and what its row shows, to the answer: whatever
/// was missed, guessed or left out, an answer of yes or no is the one the truth gives.
@Suite(.timeLimit(.minutes(3))) // limit: it only computes, so past this an input ran away
struct FilterAdapterTests {
    @Test func `what a provider saw never gives an answer the connection itself does not`() {
        var counts = FilterCount()
        for seed in UInt64(0) ..< 60000 {
            var world = SmallWorld(random: SeededGenerator(state: seed))
            let node = world.node(depth: 0)
            let (truth, seen) = world.connection()
            let found = FilterEvaluator(Filter(subject: .connections, root: node)).answer(for: seen)
            #expect(found == .notKnown || found == FilterAnswer(PlainReading.holds(node, truth)), "seed \(seed)")
            counts.add(found)
        }
        // Each answer is common, so the property is not kept by never answering.
        #expect(counts.matching > 8000)
        #expect(counts.notMatching > 8000)
        #expect(counts.notKnown > 8000)
    }

    /// Two records of a browser that differ only in where it went (docs/decisions.md #98): no filter tells them apart,
    /// alone or in a count. Were the row to show the far end, many would.
    @Test func `no filter's count over a browser's record differs with where it went`() {
        var told = 0
        for seed in UInt64(0) ..< 30000 {
            var world = SmallWorld(random: SeededGenerator(state: seed))
            let evaluator = FilterEvaluator(Filter(subject: .connections, root: world.node(depth: 0)))
            let transport = world.random.pick(Transport.allCases)
            let ends = (0 ..< 2).map { _ in
                (host: world.random.pick(SmallWorld.hosts), far: world.endpoint(transport))
            }
            func counts(_ destination: FilterDestination?) -> [FilterCount] {
                ends.map { end in
                    evaluator.count([SampleConnection.facts(destination: destination) {
                        $0.transport = transport
                        $0.hostName = .known(ObservedHostName(name: ObservedString(end.host), source: .flow))
                        $0.remote = .known(end.far)
                    }])
                }
            }
            let hidden = counts(.notKept)
            #expect(hidden[0] == hidden[1], "seed \(seed)")
            let shown = counts(nil)
            told += shown[0] == shown[1] ? 0 : 1
        }
        #expect(told > 1000)
    }
}

/// What was seen of a true connection, in whole seconds from its start.
private struct Sighting {
    /// Whether the provider looks at intervals, and so infers which side opened it.
    let looks: Bool
    let sawStart: Bool
    let firstSeen: Int
    let lastSeen: Int
    /// Up to when the caller has read the provider's events.
    let asOf: Int
    let end: ConnectionEnd?
    let sighted: Bool?

    static func date(_ seconds: Int) -> Date {
        SampleConnection.start.addingTimeInterval(Double(seconds))
    }

    /// Of a connection that lasted `length` seconds, and may be open still.
    init(of length: Int, random: inout SeededGenerator) {
        looks = random.chance(50)
        sawStart = random.chance(60)
        firstSeen = sawStart ? 0 : random.below(length + 1)
        lastSeen = firstSeen + random.below(length - firstSeen + 1)
        let isOver = random.chance(60)
        // A provider that is told of the end knows when it was. One that looks finds it gone some time after, and so
        // does one whose report of the end was lost.
        let isExact = !looks && random.chance(80)
        end = isOver
            ? ConnectionEnd(time: Self.date(isExact ? length : length + random.below(3)), isExact: isExact) : nil
        sighted = looks && !isOver ? random.chance(60) : nil
        // One its looks cannot tell of may have ended at any time since it was last seen.
        asOf = sighted == false ? length + random.below(3) : length
    }

    /// Whether every byte was counted.
    var isWhole: Bool {
        sawStart && end?.isExact == true
    }
}

private extension SmallWorld {
    /// A far end. The record of a connection that is neither TCP nor UDP has the port 0.
    mutating func endpoint(_ transport: Transport) -> Endpoint {
        Endpoint(
            address: Self.address(random.below(32)), port: transport == .other ? 0 : random.pick(Self.ports)
        )
    }

    /// Which protocols a connection used, of those it can over its transport and its far end.
    mutating func protocols(
        _ transport: Transport,
        _ address: InternetAddress,
        usesTLS: Bool
    ) -> [FilterProtocol: Bool] {
        Dictionary(uniqueKeysWithValues: FilterProtocol.allCases.map { value in
            let isUsed: Bool = switch value {
            case .tcp: transport == .tcp
            case .udp: transport == .udp
            case .ipv4: address.ipv4MappedAsIPv4.family == .ipv4
            case .ipv6: address.ipv4MappedAsIPv4.family == .ipv6
            case .tls: usesTLS
            case .arp: false
            case .mdns, .dhcp, .quic: transport == .udp && random.chance(40)
            case .icmp, .icmpv6: transport == .other && random.chance(40)
            case .ethernet, .dns, .http: random.chance(40)
            }
            return (value, isUsed)
        })
    }

    /// A true connection, and what a filter reads of it through a provider and the row.
    mutating func connection() -> (truth: SettableRecord, seen: FilterConnection) {
        let transport = random.pick([Transport.tcp, .tcp, .udp, .other])
        let far = endpoint(transport)
        let length = random.below(4)
        let sent = random.below(4)
        let received = random.below(3)
        var truth = packetLike()
        truth.farAddress = .known(.one(far.address))
        truth.farPort = .known(transport == .other ? nil : .one(far.port))
        let usesTLS = truth.connection.tls != .known(nil)
        truth.protocols = protocols(transport, far.address, usesTLS: usesTLS)
        truth.connection.sent = .known(FilterMeasure(exactly: UInt64(sent)))
        truth.connection.received = .known(FilterMeasure(exactly: UInt64(received)))
        truth.connection.duration = .known(FilterMeasure(exactly: UInt64(length) * 1000))

        let sighting = Sighting(of: length, random: &random)
        // What the caller adds may be not known or cut, but never wrong.
        let told = hidingSome(of: truth)
        let record = record(of: truth, transport, sighting, sent: sent, received: received)
        let destination: FilterDestination = random.chance(15) ? .notKept : .shown(
            hostName: told.hostName,
            address: random.chance(80) ? .known(far.address) : .unknown(.notReported),
            port: random.chance(80) ? .known(far.port) : .unknown(.notReported)
        )
        let provider = sighting.looks ? ProviderCapabilities.sampling : .contentFilter(watchOnly: false)
        let seen = FilterConnection(
            record, coverage: provider.coverage, destination: destination, actor: told.actor,
            processName: told.processName, session: told.session, tls: told.connection.tls,
            verdict: told.connection.verdict, rule: told.connection.rule, asOf: Sighting.date(sighting.asOf)
        )
        return (truth, seen)
    }

    /// What the provider reported. Its own far end is another one, so that reading it instead of the row's shows, and a
    /// direction it infers is often the wrong one.
    private mutating func record(
        of truth: SettableRecord,
        _ transport: Transport,
        _ sighting: Sighting,
        sent: Int,
        received: Int
    ) -> ObservedConnection {
        let isWrong = sighting.looks && random.chance(40)
        let counts = sighting.isWhole
            ? ByteCounts(sent: UInt64(sent), received: UInt64(received))
            : ByteCounts(sent: UInt64(random.below(sent + 1)), received: UInt64(random.below(received + 1)))
        return ObservedConnection(
            id: SampleConnection.observed.id,
            source: sighting.looks ? .sampling : .contentFilter,
            process: random.chance(80) ? truth.pid.map { ProcessKey(pid: $0, startMicroseconds: 1) }
                : .unknown(.notReported),
            transport: transport,
            local: .unknown(.notReported),
            remote: .known(endpoint(transport)),
            direction: truth.direction.map { isWrong ? ($0 == .inbound ? .outbound : .inbound) : $0 },
            hostName: .known(ObservedHostName(name: ObservedString(random.pick(Self.hosts)), source: .flow)),
            bytes: random.chance(80) ? .known(counts) : .unknown(.notCovered),
            firstSeen: Sighting.date(sighting.firstSeen),
            firstSeenIsStart: sighting.sawStart,
            lastSeen: Sighting.date(sighting.lastSeen),
            end: sighting.end,
            sighted: sighting.sighted
        )
    }
}
