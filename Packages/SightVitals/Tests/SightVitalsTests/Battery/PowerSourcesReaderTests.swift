// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

struct PowerSourcesReaderTests {
    @Test(arguments: [
        ("AC Power", PowerSupply.external),
        ("UPS Power", .external),
        ("Battery Power", .battery),
    ] as [(String, PowerSupply)])
    func `the providing power source type is read as a supply`(providing: String, supply: PowerSupply) {
        #expect(PowerSourcesReader.supply(of: providing) == supply)
    }

    @Test func `a providing type the header does not list is not read`() {
        #expect(PowerSourcesReader.supply(of: "Solar Power") == nil)
    }

    /// Reads this Mac. Asserts only what holds on any Mac, with or without a battery, and on a virtual Mac whose
    /// system may give no power source information at all.
    @Test func `a live read is consistent with itself`() {
        guard let snapshot = PowerSourcesReader.read() else { return }
        if let battery = snapshot.battery {
            #expect(battery.kind == .internalBattery)
            #expect(battery.isPresent != false)
        }
        for accessory in snapshot.accessories {
            #expect(accessory.kind != .internalBattery)
        }
        if let adapter = snapshot.adapter, case let .known(watts) = adapter.ratedPower {
            #expect(watts > 0)
        }
    }
}
