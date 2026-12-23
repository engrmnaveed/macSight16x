// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightVitals
import Testing

/// Demo mode covers exactly what the live sources cover on each Mac it describes, an Apple silicon laptop on battery
/// and the same Mac without a battery (docs/engineering/architecture.md §15.1): never a figure the live app could not
/// show. The live tables are built here the way each source builds its own, so a source that gains or loses a metric
/// fails this test until demo mode follows it.
struct DemoVitalsCoverageTests {
    /// What the battery of such a Mac publishes under the documented keys, as vitals/battery.md records it: no
    /// voltage, no health and no design capacity. The values play no part; which keys there are decides the table.
    static var battery: [String: Any] {
        [
            "Type": "InternalBattery",
            "Is Present": true,
            "Power Source State": "Battery Power",
            "Current Capacity": 78,
            "Max Capacity": 100,
            "Time to Empty": 312,
            "Time to Full Charge": 0,
            "Is Charging": false,
            "Is Charged": false,
            "Current": 1,
        ]
    }

    /// What such a battery's registry entry publishes under the keys the project reads, as vitals/battery.md records
    /// it. Again the keys decide, not the values, but for the power drawn: the copy guide's 14.2 W, in milliwatts,
    /// which the power source's read at "now" is compared with.
    static var registry: [String: Any] {
        [
            "CycleCount": 1,
            "Voltage": 1,
            "BatteryData": ["NominalChargeCapacity": 1, "DesignCapacity": 1],
            "PowerTelemetryData": ["SystemLoad": 14200],
        ]
    }

    /// What the live sources read of a Mac's power: the laptop's battery with its registry entry and nothing else, or,
    /// without a battery, no power source at all and external power. The entry is offered on both Macs and added the
    /// way the live read adds it, which asks for none where there is no battery.
    static func power(of mac: DemoMac) -> PowerSourcesSnapshot {
        PowerSourcesSnapshot(
            sources: mac == .laptop ? [PowerSourceDescription(KeyedValues { battery[$0] })] : [],
            supply: mac == .laptop ? .battery : .external,
            adapter: nil,
            isLowPowerModeEnabled: false
        ).addingRegistry { BatteryRegistrySnapshot(KeyedValues { registry[$0] }) }
    }

    /// The table each live source gives on that Mac. The battery and power sources are the live ones, reading what the
    /// Mac's power would give them.
    static func liveTables(of mac: DemoMac) async -> [MetricSourceID: SourceCapabilities] {
        let snapshot = power(of: mac)
        let reads = PowerSourcesRead(read: { snapshot }, pause: .zero)
        return await [
            "cpu": CPUSource.capabilities(givesLevels: CoreLayout.isDocumented(levelCount: 2)),
            "memory": SourceCapabilities(coverage: MemorySource.coverage),
            "network": NetworkSource.available,
            "disk.space": SourceCapabilities(coverage: DiskSpaceMetrics.coverage, rule: DiskSpaceMetrics.rule),
            "disk.io": SourceCapabilities(coverage: DiskIOMetrics.coverage),
            "battery": BatterySource(reads: reads).capabilities(),
            "power": PowerSource(reads: reads).capabilities(),
            "gpu": SourceCapabilities(coverage: GPUReadings.coverage(of: driver)),
            "thermal": ThermalSource(read: { .nominal }).capabilities(),
            "temperature": SourceCapabilities(
                coverage: TemperatureReadings.coverage(of: mac == .laptop ? [.unplaced, .battery, .ssd] : [
                    .unplaced, .ssd,
                ]),
                rule: TemperatureSource.rule
            ),
            "fans": SourceCapabilities(coverage: [FanMetric.speed: .exact]),
            "component.power": SourceCapabilities(
                coverage: Dictionary(uniqueKeysWithValues: PowerComponent.allCases.map { ($0.metric, .exact) }),
                rule: ComponentPowerSource.rule
            ),
        ]
    }

    /// A GPU's driver that publishes both of the figures the project reads. Which there are decides the table.
    static let driver = GPUStatistics(deviceUtilization: 1, memoryInUse: 1)

    @Test(arguments: DemoMac.allCases)
    func `demo covers what the live sources cover on each sample Mac`(mac: DemoMac) async {
        let demo = await Hour.atNow(on: mac).capabilities()
        let live = await Self.liveTables(of: mac)
        #expect(Set(demo.keys) == Set(live.keys))
        for (source, table) in live {
            #expect(demo[source] == table, "\(source.text) differs from the live table")
        }
    }

    /// What only a Mac with a battery gives: everything the battery source reads, the power drawn, which the power
    /// source reads from the battery's registry entry, and the battery's temperature.
    static let batteryFigures: [MetricName] = [
        BatteryMetric.charge, BatteryMetric.state, BatteryMetric.timeToEmpty, BatteryMetric.timeToFull,
        BatteryMetric.health, BatteryMetric.maximumCapacity, BatteryMetric.cycles, BatteryMetric.current,
        BatteryMetric.voltage, PowerMetric.draw, TemperatureMetric.battery,
    ]

    private static func covered(in tables: [MetricSourceID: SourceCapabilities]) -> [MetricName] {
        batteryFigures.filter { name in tables.values.contains { $0.coverage(of: name) != .unavailable } }
    }

    /// The laptop gives each of them but health, which such a battery does not publish.
    @Test func `the sample Mac without a battery has no figure a battery gives`() async throws {
        let onLaptop = await Self.covered(in: Hour.atNow(on: .laptop).capabilities())
        #expect(onLaptop == Self.batteryFigures.filter { $0 != BatteryMetric.health })
        let session = DemoSession(scenario: Day.scenario, mac: .withoutBattery)
        session.start()
        #expect(await Self.covered(in: session.vitals.capabilities()).isEmpty)
        #expect(await Self.covered(in: Self.liveTables(of: .withoutBattery)).isEmpty)
        for name in Self.batteryFigures {
            #expect(await session.vitals.latest(of: MetricID(name)) == nil, "\(name.text)")
            #expect(await session.vitals.points(of: MetricID(name), since: .distantPast).isEmpty, "\(name.text)")
            #expect(try await session.history.metrics(named: name).isEmpty, "\(name.text)")
        }
    }

    @Test(arguments: DemoMac.allCases)
    func `demo has a facts type wherever the live source has one`(mac: DemoMac) async {
        let provider = Hour.atNow(on: mac)
        #expect(await provider.facts(CPUFacts.self).isKnown)
        #expect(await provider.facts(MemoryFacts.self).isKnown)
        #expect(await provider.facts(NetworkFacts.self).isKnown)
        #expect(await provider.facts(DiskSpaceFacts.self).isKnown)
        #expect(await provider.facts(DiskIOFacts.self).isKnown)
        #expect(await provider.facts(FanFacts.self).isKnown)
        #expect(await provider.facts(PowerFacts.self) == .known(PowerFacts(Self.power(of: mac))))
    }

    /// The power source's read at "now" is what the live source reads of that Mac's power.
    @Test(arguments: DemoMac.allCases)
    func `demo reads the power each sample Mac runs on`(mac: DemoMac) async throws {
        let snapshot = Self.power(of: mac)
        let sample = try #require(await Hour.atNow(on: mac).latestSample(of: PowerMetric.source))
        let live = PowerReadings.readings(from: snapshot, coverage: PowerCoverage.coverage(of: snapshot))
        #expect(sample.readings == live)
    }
}
