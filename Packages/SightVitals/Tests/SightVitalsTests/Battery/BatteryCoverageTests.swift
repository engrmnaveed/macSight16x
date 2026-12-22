// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct BatteryCoverageTests {
    static let always: Set<MetricName> = [
        BatteryMetric.charge, BatteryMetric.state, BatteryMetric.timeToEmpty, BatteryMetric.timeToFull,
    ]

    /// The coverage for a battery's fixture and, when there is one, its registry entry's.
    static func coverage(_ battery: [String: Any], registry: [String: Any]? = nil) -> [MetricName: Coverage] {
        BatteryCoverage.coverage(
            of: BatteryFixtures.battery(battery),
            registry: registry.map(BatteryFixtures.registrySnapshot)
        )
    }

    @Test func `without a registry entry, a battery like this Mac's covers current and no key it does not publish`() {
        let coverage = Self.coverage(BatteryFixtures.full)
        #expect(Set(coverage.keys) == Self.always.union([BatteryMetric.current]))
        #expect(coverage.values.allSatisfy { $0 == .exact })
    }

    @Test func `with its registry entry, a battery like this Mac's covers everything but health`() {
        let coverage = Self.coverage(BatteryFixtures.full, registry: BatteryFixtures.registry)
        #expect(Set(coverage.keys) == Self.always.union([
            BatteryMetric.current, BatteryMetric.voltage, BatteryMetric.maximumCapacity, BatteryMetric.cycles,
        ]))
        #expect(coverage.values.allSatisfy { $0 == .exact })
    }

    @Test func `a battery that publishes every documented key covers every metric but the cycles`() {
        let coverage = Self.coverage(BatteryFixtures.everyKey)
        #expect(Set(coverage.keys) == Self.always.union([
            BatteryMetric.current, BatteryMetric.voltage, BatteryMetric.health, BatteryMetric.maximumCapacity,
        ]))
    }

    @Test func `health is covered when either key is published, even with a value the header does not list`() {
        for published in [["BatteryHealth": "Good"], ["BatteryHealthCondition": "Something New"]] {
            let coverage = Self.coverage(BatteryFixtures.full.with(published))
            #expect(coverage[BatteryMetric.health] == .exact)
        }
    }

    @Test func `maximum capacity needs both the design and the nominal capacity`() {
        let designOnly = Self.coverage(BatteryFixtures.full.with(["DesignCapacity": 5000]))
        #expect(designOnly[BatteryMetric.maximumCapacity] == nil)
    }

    @Test func `each registry metric is covered only when its own key is there`() {
        let keys = [
            ("CycleCount", BatteryMetric.cycles), ("Voltage", BatteryMetric.voltage),
            ("BatteryData", BatteryMetric.maximumCapacity),
        ]
        for (key, metric) in keys {
            let whole = Self.coverage(BatteryFixtures.full, registry: BatteryFixtures.registry)
            let without = Self.coverage(BatteryFixtures.full, registry: BatteryFixtures.registry.without(key))
            #expect(whole[metric] == .exact)
            #expect(without == whole.filter { $0.key != metric }, "\(key)")
        }
        for half in ["DesignCapacity", "NominalChargeCapacity"] {
            let registry = BatteryFixtures.registry.with(["BatteryData": [half: 5000]])
            let coverage = Self.coverage(BatteryFixtures.full, registry: registry)
            #expect(coverage[BatteryMetric.maximumCapacity] == nil, "\(half)")
        }
    }
}
