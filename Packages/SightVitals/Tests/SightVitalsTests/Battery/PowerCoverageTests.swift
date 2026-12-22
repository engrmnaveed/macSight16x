// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct PowerCoverageTests {
    static let always: [MetricName: Coverage] = [
        PowerMetric.supply: .exact, PowerMetric.lowPowerMode: .exact, PowerMetric.upsCharge: .sampled,
    ]

    @Test func `a Mac with a battery covers the adapter rating, with or without an adapter`() {
        for adapter in [BatteryFixtures.adapter, nil] {
            let coverage = PowerCoverage.coverage(of: BatteryFixtures.snapshot(
                [BatteryFixtures.full],
                adapter: adapter
            ))
            #expect(coverage == Self.always.merging([PowerMetric.adapterRating: .exact]) { $1 })
        }
    }

    @Test func `a desktop with no adapter does not cover the adapter rating`() {
        #expect(PowerCoverage.coverage(of: BatteryFixtures.snapshot([], adapter: nil)) == Self.always)
    }

    @Test func `a Mac without a battery that has an adapter covers its rating`() {
        let coverage = PowerCoverage.coverage(of: BatteryFixtures.snapshot([]))
        #expect(coverage[PowerMetric.adapterRating] == .exact)
    }

    @Test func `the power drawn is covered where the battery's registry entry publishes it`() {
        func covered(_ battery: [String: Any], _ registry: [String: Any]?) -> Coverage? {
            PowerCoverage.coverage(of: BatteryFixtures.snapshot([battery], registry: registry))[PowerMetric.draw]
        }
        #expect(covered(BatteryFixtures.full, BatteryFixtures.registry) == .exact)
        #expect(covered(BatteryFixtures.full, nil) == nil)
        #expect(covered(BatteryFixtures.full, BatteryFixtures.registry.without("PowerTelemetryData")) == nil)
        // The other figures of the same dictionary do not stand in for it.
        let others = BatteryFixtures.registry.with([
            "PowerTelemetryData": ["BatteryPower": 11900, "SystemPowerIn": 12000],
        ])
        #expect(covered(BatteryFixtures.full, others) == nil)
        // A desktop with only a UPS has no battery entry to ask.
        #expect(covered(BatteryFixtures.ups, BatteryFixtures.registry) == nil)
    }
}
