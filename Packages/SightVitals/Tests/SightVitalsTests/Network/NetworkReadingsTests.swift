// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
@testable import SightVitals
import Testing

struct NetworkReadingsTests {
    typealias Fixture = NetworkFixtures
    static let connected = NetworkPathState(connectivity: .connected, isExpensive: false, isConstrained: false)

    /// Readings for a read that follows `previous` by `elapsed`, checked against the source's capabilities.
    static func readings(
        _ current: NetworkSnapshot,
        after previous: NetworkSnapshot?,
        elapsed: Duration?,
        path: NetworkPathState? = connected
    ) -> MetricReadings {
        let readings = NetworkReadings.make(current: current, previous: previous, elapsed: elapsed, path: path)
        #expect(NetworkSource.available.contradictions(in: readings).isEmpty)
        return readings
    }

    static func steady(received: UInt64 = 0, sent: UInt64 = 0) -> NetworkSnapshot {
        Fixture.snapshot(Fixture.steady(received: received, sent: sent), counting: Fixture.steadyCounted)
    }

    @Test func `the first read has each interface's counters, and no totals or rates`() {
        let readings = Self.readings(Self.steady(), after: nil, elapsed: nil)

        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceived, "en0")] == .known(100_000))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceSent, "en0")] == .known(40000))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceived, "lo0")] == .known(5000))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceSentRate, "utun3")] == .unknown(.notReported))
        // With no previous read, every counter in the totals is new to them.
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.sent)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.sentRate)] == .unknown(.notReported))
    }

    @Test func `a continuous read gives each interface's rate and the counted total`() {
        let readings = Self.readings(
            Self.steady(received: 6000, sent: 2000),
            after: Self.steady(),
            elapsed: .seconds(2)
        )

        // Four interfaces with four metrics each, four totals and three path readings.
        #expect(readings.count == 23)
        for name in ["lo0", "en0", "en5", "utun3"] {
            #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, name)] == .known(3000))
            #expect(readings[Fixture.id(NetworkMetrics.interfaceSentRate, name)] == .known(1000))
        }
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .known(6000))
        #expect(readings[Fixture.id(NetworkMetrics.sentRate)] == .known(2000))
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(132_000))
        #expect(readings[Fixture.id(NetworkMetrics.sent)] == .known(52000))
    }

    @Test(arguments: [nil, Duration.zero, .seconds(-1)])
    func `a hole before the read leaves every rate unknown`(elapsed: Duration?) {
        let readings = Self.readings(Self.steady(received: 6000), after: Self.steady(), elapsed: elapsed)

        for name in ["lo0", "en0", "en5", "utun3"] {
            #expect(readings[Fixture.id(NetworkMetrics.interfaceReceived, name)]?.isKnown == true)
            #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, name)] == .unknown(.notReported))
            #expect(readings[Fixture.id(NetworkMetrics.interfaceSentRate, name)] == .unknown(.notReported))
        }
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(132_000))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.sentRate)] == .unknown(.notReported))
    }

    @Test func `a counter that went backwards leaves that rate and its total unknown`() {
        let before = Self.steady()
        var interfaces = Fixture.steady(received: 1000, sent: 500)
        // en0 was reset: its received count starts again from a small number; its sent count still grows.
        interfaces[1] = Fixture.interface("en0", received: 700, sent: 40500)
        let readings = Self.readings(
            Fixture.snapshot(interfaces, counting: Fixture.steadyCounted),
            after: before,
            elapsed: .seconds(1)
        )

        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceived, "en0")] == .known(700))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceSentRate, "en0")] == .known(500))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en5")] == .known(1000))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.sentRate)] == .known(1000))
        // The received total would fall, so it is unknown; the sent total did not go backwards.
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.sent)] == .known(49000))
    }

    @Test func `a new interface under a known name starts a new history`() {
        // en5 went away between two reads and another interface took its name, with counters of its own.
        var replaced = Fixture.steady(received: 1000)
        replaced[2] = Fixture.interface("en5", received: 300, sent: 9000)
        let first = Self.readings(
            Fixture.snapshot(replaced, counting: Fixture.steadyCounted),
            after: Self.steady(),
            elapsed: .seconds(1)
        )
        #expect(first[Fixture.id(NetworkMetrics.interfaceReceived, "en5")] == .known(300))
        #expect(first[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en5")] == .unknown(.notReported))
        #expect(first[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .known(1000))
        #expect(first[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))
        #expect(first[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(first[Fixture.id(NetworkMetrics.sent)] == .known(49000))

        // The next read goes on from the new counters, with no wrap assumed.
        var grown = Fixture.steady(received: 2000)
        grown[2] = Fixture.interface("en5", received: 800, sent: 9100)
        let next = Self.readings(
            Fixture.snapshot(grown, counting: Fixture.steadyCounted),
            after: Fixture.snapshot(replaced, counting: Fixture.steadyCounted),
            elapsed: .seconds(1)
        )
        #expect(next[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en5")] == .known(500))
        #expect(next[Fixture.id(NetworkMetrics.receivedRate)] == .known(1500))
        #expect(next[Fixture.id(NetworkMetrics.received)] == .known(102_800))
    }

    @Test func `a counter near the top of 32 bits that drops is not treated as a wrap`() {
        // If the system ever wrapped counters at 2^32, the drop must read as unknown, never as a repaired rate.
        let top = Fixture.snapshot([Fixture.interface("en0", received: 4_294_967_000, sent: 0)], counting: ["en0"])
        let low = Fixture.snapshot([Fixture.interface("en0", received: 1000, sent: 0)], counting: ["en0"])
        let readings = Self.readings(low, after: top, elapsed: .seconds(1))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceSentRate, "en0")] == .known(0))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.sent)] == .known(0))
    }

    @Test func `a counted interface that appears has no rate yet, and the totals wait a read`() {
        let appeared = Fixture.steady(received: 1000) + [Fixture.interface("en7", received: 900, sent: 300)]
        let counted = Fixture.steadyCounted.union(["en7"])
        let first = Self.readings(
            Fixture.snapshot(appeared, counting: counted),
            after: Self.steady(),
            elapsed: .seconds(1)
        )

        #expect(first[Fixture.id(NetworkMetrics.interfaceReceived, "en7")] == .known(900))
        #expect(first[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en7")] == .unknown(.notReported))
        #expect(first[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .known(1000))
        #expect(first[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(first[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))

        let grown = Fixture.steady(received: 2000) + [Fixture.interface("en7", received: 1400, sent: 300)]
        let second = Self.readings(
            Fixture.snapshot(grown, counting: counted),
            after: Fixture.snapshot(appeared, counting: counted),
            elapsed: .seconds(1)
        )
        #expect(second[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en7")] == .known(500))
        #expect(second[Fixture.id(NetworkMetrics.receivedRate)] == .known(2500))
        #expect(second[Fixture.id(NetworkMetrics.received)] == .known(125_400))
    }

    @Test func `an interface that is not counted can appear without touching the totals`() {
        let appeared = Fixture.steady(received: 1000)
            + [Fixture.interface("utun4", linkType: IFT_OTHER, received: 50, sent: 50)]
        let readings = Self.readings(
            Fixture.snapshot(appeared, counting: Fixture.steadyCounted),
            after: Self.steady(),
            elapsed: .seconds(1)
        )

        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "utun4")] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .known(2000))
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(122_000))
    }

    @Test func `an interface that disappears has no readings, and the totals are unknown for that read`() {
        let remaining = Fixture.steady(received: 1000).filter { $0.name != ObservedString("en5") }
        let readings = Self.readings(
            Fixture.snapshot(remaining, counting: ["en0"]),
            after: Self.steady(),
            elapsed: .seconds(1)
        )

        #expect(!readings.keys.contains { $0.instance == .named(ObservedString("en5")) })
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .known(1000))
        // The received total would fall by en5's counter: unknown, so a chart breaks instead of dropping.
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))

        let next = Self.readings(
            Fixture.snapshot(
                Fixture.steady(received: 2000).filter { $0.name != ObservedString("en5") },
                counting: ["en0"]
            ),
            after: Fixture.snapshot(remaining, counting: ["en0"]),
            elapsed: .seconds(1)
        )
        #expect(next[Fixture.id(NetworkMetrics.received)] == .known(102_000))
        #expect(next[Fixture.id(NetworkMetrics.receivedRate)] == .known(1000))
    }

    @Test func `the totals count ports once, and leave out loopback, tunnels, bridges and peer-to-peer`() {
        /// A VPN: 1,000 bytes went through the tunnel, and en0 carried them with 100 bytes of overhead.
        /// A bridge: en1 is a member of bridge0, so the same 400 bytes pass both.
        /// Loopback, Apple's peer-to-peer interface and a virtual machine's interface carry traffic of their own.
        func interfaces(_ step: UInt64) -> [NetworkInterfaceCounters] {
            [
                Fixture.interface("lo0", linkType: IFT_LOOP, received: 9000 * step, sent: 9000 * step),
                Fixture.interface("en0", received: 1100 * step, sent: 1100 * step),
                Fixture.interface("utun3", linkType: IFT_OTHER, received: 1000 * step, sent: 1000 * step),
                Fixture.interface("en1", received: 400 * step, sent: 400 * step),
                Fixture.interface("bridge0", linkType: IFT_BRIDGE, received: 400 * step, sent: 400 * step),
                Fixture.interface("awdl0", received: 700 * step, sent: 700 * step),
                Fixture.interface("vmenet0", received: 300 * step, sent: 300 * step),
                Fixture.interface("gif0", linkType: IFT_GIF, received: 0, sent: 0, isUp: false),
            ]
        }
        // What System Configuration lists on such a Mac: its Wi-Fi port, its wired ports and the bridge.
        let listed: [ObservedString: NetworkInterfaceKind] = [
            ObservedString("en0"): .wifi,
            ObservedString("en1"): .wired,
            ObservedString("bridge0"): NetworkKindReader.kind(systemConfigurationType: "Bridge"),
        ]
        func snapshot(_ step: UInt64) -> NetworkSnapshot {
            let present = interfaces(step)
            let kinds = NetworkInterfaceKind.kinds(of: present, answered: Set(present.map(\.name)), listed: listed)
            return NetworkSnapshot(interfaces: present, kinds: kinds)
        }
        let before = snapshot(1)
        let after = snapshot(3)

        #expect(after.counted == .known([ObservedString("en0"), ObservedString("en1")]))
        let readings = Self.readings(after, after: before, elapsed: .seconds(2))
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(4500))
        #expect(readings[Fixture.id(NetworkMetrics.sent)] == .known(4500))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .known(1500))
        #expect(readings[Fixture.id(NetworkMetrics.sentRate)] == .known(1500))
        // Every interface still has readings of its own.
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "utun3")] == .known(1000))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "lo0")] == .known(9000))
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "gif0")] == .known(0))
    }

    @Test func `the totals are unknown when the kinds are`() {
        let unknown = NetworkSnapshot(interfaces: Fixture.steady(received: 1000), counted: .unknown(.notReported))
        let readings = Self.readings(unknown, after: Self.steady(), elapsed: .seconds(1))

        for name in [
            NetworkMetrics.received,
            NetworkMetrics.sent,
            NetworkMetrics.receivedRate,
            NetworkMetrics.sentRate,
        ] {
            #expect(readings[Fixture.id(name)] == .unknown(.notReported))
        }
        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceivedRate, "en0")] == .known(1000))

        // The read after the kinds come back has no totals yet: the previous read counted nothing known.
        let next = Self.readings(Self.steady(received: 2000), after: unknown, elapsed: .seconds(1))
        #expect(next[Fixture.id(NetworkMetrics.received)] == .unknown(.notReported))
        #expect(next[Fixture.id(NetworkMetrics.receivedRate)] == .unknown(.notReported))
        let after = Self.readings(Self.steady(received: 3000), after: Self.steady(received: 2000), elapsed: .seconds(1))
        #expect(after[Fixture.id(NetworkMetrics.received)] == .known(126_000))
    }

    @Test func `a repeated name keeps the first interface`() {
        let interfaces = [
            Fixture.interface("en0", received: 10, sent: 20),
            Fixture.interface("en0", received: 999, sent: 999),
        ]
        let snapshot = Fixture.snapshot(interfaces, counting: ["en0"])
        let readings = Self.readings(snapshot, after: snapshot, elapsed: .seconds(1))

        #expect(readings[Fixture.id(NetworkMetrics.interfaceReceived, "en0")] == .known(10))
        #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(10))
    }

    @Test func `no interfaces give known zero totals and nothing else`() {
        let empty = Fixture.snapshot([], counting: [])
        let readings = Self.readings(empty, after: empty, elapsed: .seconds(1))

        #expect(readings[Fixture.id(NetworkMetrics.received)] == .known(0))
        #expect(readings[Fixture.id(NetworkMetrics.receivedRate)] == .known(0))
        #expect(readings.count == 7)
    }
}
