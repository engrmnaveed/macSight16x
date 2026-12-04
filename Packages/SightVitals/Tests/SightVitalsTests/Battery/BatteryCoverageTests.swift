// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct BatteryCoverageTests {
    static let always: Set<MetricName> = [
        BatteryMetric.charge, BatteryMetric.state, BatteryMetric.timeToEmpty, BatteryMetric.timeToFull,
        BatteryMetric.supply, BatteryMetric.adapterPower, BatteryMetric.lowPowerMode, BatteryMetric.accessoryCharge,
    ]

    @Test func `a battery like this Mac's covers current and none of the keys it does not publish`() {
        let coverage = BatteryCoverage.coverage(of: BatteryFixtures.battery(BatteryFixtures.full))
        #expect(Set(coverage.keys) == Self.always.union([BatteryMetric.current]))
        #expect(coverage[BatteryMetric.accessoryCharge] == .sampled)
        #expect(coverage[BatteryMetric.charge] == .exact)
    }

    @Test func `a battery that publishes every documented key covers every metric`() {
        let coverage = BatteryCoverage.coverage(of: BatteryFixtures.battery(BatteryFixtures.everyKey))
        #expect(Set(coverage.keys) == Self.always.union([
            BatteryMetric.current, BatteryMetric.voltage, BatteryMetric.health, BatteryMetric.maximumCapacity,
        ]))
    }

    @Test func `health is covered when either key is published, even with a value the header does not list`() {
        for published in [["BatteryHealth": "Good"], ["BatteryHealthCondition": "Something New"]] {
            let battery = BatteryFixtures.battery(BatteryFixtures.full.with(published))
            #expect(BatteryCoverage.coverage(of: battery)[BatteryMetric.health] == .exact)
        }
    }

    @Test func `maximum capacity needs both the design and the nominal capacity`() {
        let designOnly = BatteryFixtures.battery(BatteryFixtures.full.with(["DesignCapacity": 5000]))
        #expect(BatteryCoverage.coverage(of: designOnly)[BatteryMetric.maximumCapacity] == nil)
    }

    @Test func `the rule is slower than the standard one, and within the framework's bounds`() {
        let rule = BatteryCoverage.rule
        #expect(rule.whileWatched == .seconds(5))
        #expect(rule.otherwise == .seconds(60))
        #expect(rule.whileWatched >= SamplingRule.standard.whileWatched)
    }
}
