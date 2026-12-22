// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightVitals
import Testing

/// Demo mode covers exactly what the live sources cover on the Mac it describes, an Apple silicon laptop on battery
/// (docs/engineering/architecture.md §15.1): never a figure the live app could not show. The live tables are built
/// here the way each source builds its own, so a source that gains or loses a metric fails this test until demo mode
/// follows it.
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
    /// it. Again the keys decide, not the values.
    static var registry: [String: Any] {
        [
            "CycleCount": 1,
            "Voltage": 1,
            "BatteryData": ["NominalChargeCapacity": 1, "DesignCapacity": 1],
            "PowerTelemetryData": ["SystemLoad": 1],
        ]
    }

    /// The table each live source gives on that Mac.
    static var liveTables: [MetricSourceID: SourceCapabilities] {
        let battery = PowerSourceDescription(PowerSourceValues { Self.battery[$0] })
        let registry = BatteryRegistrySnapshot(PowerSourceValues { Self.registry[$0] })
        let snapshot = PowerSourcesSnapshot(
            sources: [battery],
            supply: .battery,
            adapter: nil,
            isLowPowerModeEnabled: false,
            batteryRegistry: registry
        )
        return [
            "cpu": CPUSource.capabilities(givesLevels: CoreLayout.isDocumented(levelCount: 2)),
            "memory": SourceCapabilities(coverage: MemorySource.coverage),
            "network": NetworkSource.available,
            "disk.space": SourceCapabilities(coverage: DiskSpaceMetrics.coverage, rule: DiskSpaceMetrics.rule),
            "disk.io": SourceCapabilities(coverage: DiskIOMetrics.coverage),
            "battery": SourceCapabilities(
                coverage: BatteryCoverage.coverage(of: battery, registry: registry),
                rule: PowerSourcesRead.rule
            ),
            "power": SourceCapabilities(coverage: PowerCoverage.coverage(of: snapshot), rule: PowerSourcesRead.rule),
        ]
    }

    @Test func `demo covers what the live sources cover on an Apple silicon laptop on battery`() async {
        let demo = await Hour.atNow.capabilities()
        let live = Self.liveTables
        #expect(Set(demo.keys) == Set(live.keys))
        for (source, table) in live {
            #expect(demo[source] == table, "\(source.text) differs from the live table")
        }
    }

    @Test func `demo has a facts type wherever the live source has one`() async {
        #expect(await Hour.atNow.facts(CPUFacts.self).isKnown)
        #expect(await Hour.atNow.facts(MemoryFacts.self).isKnown)
        #expect(await Hour.atNow.facts(NetworkFacts.self).isKnown)
        #expect(await Hour.atNow.facts(DiskSpaceFacts.self).isKnown)
        #expect(await Hour.atNow.facts(DiskIOFacts.self).isKnown)
        #expect(await Hour.atNow.facts(PowerFacts.self).isKnown)
    }
}
