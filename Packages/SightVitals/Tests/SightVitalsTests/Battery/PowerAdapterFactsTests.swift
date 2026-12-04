// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct PowerAdapterFactsTests {
    @Test func `an adapter's documented keys are read, in watts and amperes`() {
        let adapter = PowerAdapterFacts(BatteryFixtures.values(BatteryFixtures.adapter))
        #expect(adapter.ratedPower == .known(65))
        #expect(adapter.ratedCurrent == .known(3.25))
        #expect(adapter.adapterID == .known(0))
        #expect(adapter.familyCode == .known(7))
        #expect(adapter.revision == .unknown(.notReported))
        #expect(adapter.source == .unknown(.notReported))
    }

    @Test(arguments: [0, -5])
    func `a rating that is not above zero is not reported`(watts: Int) {
        let adapter = PowerAdapterFacts(BatteryFixtures.values(BatteryFixtures.adapter.with(["Watts": watts])))
        #expect(adapter.ratedPower == .unknown(.notReported))
    }

    @Test func `facts say whether there is a battery, and code and decode`() throws {
        let laptop = BatteryFacts(BatteryFixtures.snapshot([BatteryFixtures.full]))
        let desktop = BatteryFacts(BatteryFixtures.snapshot([], adapter: nil))
        #expect(laptop.hasBattery)
        #expect(laptop.adapter?.ratedPower == .known(65))
        #expect(!desktop.hasBattery)
        #expect(desktop.adapter == nil)
        for facts in [laptop, desktop] {
            let decoded = try JSONDecoder().decode(BatteryFacts.self, from: JSONEncoder().encode(facts))
            #expect(decoded == facts)
        }
    }
}
