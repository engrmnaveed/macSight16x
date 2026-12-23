// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The filter's decision cannot be anything but a way to let the flow go: allowed outright, or let go with its data
/// watched, every byte of it passed.
struct WatchVerdictTests {
    /// Whether a verdict lets its flow go. An exhaustive switch with no default: a case added to `WatchVerdict` does
    /// not compile here until it is judged.
    static func letsGo(_ verdict: WatchVerdict) -> Bool {
        switch verdict {
        case .allow:
            true
        case let .watchData(plan, _):
            DataDirection.allCases.contains { plan.peek($0) != nil }
                && DataDirection.allCases.allSatisfy { (plan.peek($0)?.bytes ?? 0) <= PeekSize.largestBytes }
        }
    }

    /// Whether an answer to a chunk of `count` bytes passes every one of them. Exhaustive, with no default.
    static func passesEveryByte(_ step: DataStep, of count: Int) -> Bool {
        switch step {
        case let .passAll(peek):
            ChunkAnswer(shown: count, peek: peek).passing == count && peek.bytes <= PeekSize.largestBytes
        case .allowRest:
            true
        }
    }

    @Test func `every mode maps every flow to a verdict that lets it go, and every chunk to one that passes it`() {
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                let inForce = ModeInForce(mode: mode, scope: scope)
                for port in PortClass.allCases {
                    for transport in Transport.allCases {
                        let flow = Samples.flow(transport: transport, port: port)
                        let verdict = WatchRule.verdict(for: flow, in: inForce)
                        let wanted = Self.expected(mode, scope: scope, port: port, transport: transport)
                        let named = "\(mode) \(scope) \(port) \(transport)"
                        #expect(Self.letsGo(verdict), "\(named)")
                        #expect(verdict == wanted, "\(named)")
                        for direction in DataDirection.allCases {
                            let step = inForce.step(direction, port: port, transport: transport)
                            for count in [0, 1, 16384, 262_144, 1_048_576, 1_048_577] {
                                #expect(Self.passesEveryByte(step, of: count), "\(named) \(direction)")
                            }
                        }
                    }
                }
            }
        }
    }

    /// The verdict a mode must map a flow to. An exhaustive switch over the modes, with no default: a new mode does not
    /// compile until it is given the verdict it must map to.
    static func expected(_ mode: DataMode, scope: DataScope, port: PortClass, transport: Transport) -> WatchVerdict {
        guard scope.admits(port) else {
            return .allow(reporting: .never)
        }
        let rate = StatisticsModesTests.asked(by: mode).atStart
        switch mode {
        case .off, .allowOutright, .statisticsLow, .statisticsMedium, .statisticsHigh:
            return .allow(reporting: rate)
        case .outbound16KiB, .outbound256KiB, .outbound1MiB, .both256KiB:
            return mode.plan.map { .watchData($0, reporting: rate) } ?? .allow(reporting: rate)
        case .firstBytes, .firstBytesStatistics, .firstBytesStatisticsAtStart:
            let taken = transport == .tcp && (port == .https || port == .lab)
            return taken ? .watchData(.firstOutboundChunk(.kib16), reporting: rate) : .allow(reporting: rate)
        }
    }

    @Test func `with no data mode, every flow is allowed outright, and no report of it asked for while it is open`() {
        for port in PortClass.allCases {
            #expect(WatchRule.verdict(for: Samples.flow(port: port), in: .off) == .allow(reporting: .never))
        }
    }

    @Test(arguments: [UInt64(1), 2, 3, 0x5EED, 0xDEAD_BEEF])
    func `no flow, of any facts, in any mode, gets anything but a verdict that lets it go`(seed: UInt64) {
        var generator = SeededGenerator(seed: seed)
        var others = 0
        for _ in 0 ..< 50000 {
            let flow = RandomFlows.flow(using: &generator)
            let mode = ModeInForce(
                mode: RandomFlows.pick(DataMode.allCases, &generator),
                scope: RandomFlows.pick(DataScope.allCases, &generator)
            )
            let verdict = WatchRule.verdict(for: flow, in: mode)
            let expected = Self.expected(mode.mode, scope: mode.scope, port: flow.port, transport: flow.transport)
            if !Self.letsGo(verdict) || verdict != expected {
                others += 1
            }
        }
        #expect(others == 0, "seed \(seed)")
    }
}

/// Flows with every fact drawn at random, from every case each fact can take.
enum RandomFlows {
    static func flow(using generator: inout SeededGenerator) -> NewFlow {
        NewFlow(
            key: FlowKey(high: generator.next(), low: generator.next()),
            isSocket: Bool.random(using: &generator),
            direction: pick(Direction.allCases, &generator),
            family: pick(Family.allCases, &generator),
            transport: pick(Transport.allCases, &generator),
            appToken: token(&generator),
            processToken: token(&generator),
            address: pick(AddressClass.allCases, &generator),
            port: pick(PortClass.allCases, &generator),
            hostname: HostnameFacts(
                shape: pick(HostnameShape.allCases, &generator),
                length: pick(NameLength.allCases, &generator),
                lab: pick(LabName.allCases, &generator)
            )
        )
    }

    static func pick<T>(_ cases: [T], _ generator: inout SeededGenerator) -> T {
        cases[Int(generator.next() % UInt64(cases.count))]
    }

    static func token(_ generator: inout SeededGenerator) -> TokenRead {
        switch generator.next() % 3 {
        case 0: .absent
        case 1: .malformed
        default: .present(TokenFacts(
                pid: Int32(truncatingIfNeeded: generator.next() % 70000),
                pidVersion: Int32(truncatingIfNeeded: generator.next() % 8)
            ))
        }
    }
}
