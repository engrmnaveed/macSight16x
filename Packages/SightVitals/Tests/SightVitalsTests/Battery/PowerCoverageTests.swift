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
}
