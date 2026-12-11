// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The filter's decision cannot be anything but allow.
struct WatchVerdictTests {
    @Test func `allow is the only verdict there is`() {
        #expect(WatchVerdict.allCases == [.allow])
    }

    @Test(arguments: [UInt64(1), 2, 3, 0x5EED, 0xDEAD_BEEF])
    func `no flow, of any facts, gets anything but allow`(seed: UInt64) {
        var generator = SeededGenerator(seed: seed)
        var others = 0
        for _ in 0 ..< 50000 {
            let flow = RandomFlows.flow(using: &generator)
            if WatchRule.verdict(for: flow) != .allow {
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
            start: start(&generator),
            startReadNs: generator.next() >> 40,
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

    static func start(_ generator: inout SeededGenerator) -> ProcessRead? {
        switch generator.next() % 3 {
        case 0: nil
        case 1: .failed(errno: Int32(truncatingIfNeeded: generator.next() % 100))
        default: .read(ProcessStart(seconds: generator.next() % 2_000_000_000, microseconds: 5, parent: 1))
        }
    }
}
