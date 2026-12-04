// SPDX-License-Identifier: Apache-2.0

import IOKit.ps
import SightCore
@testable import SightVitals
import Testing

struct PowerSourceDescriptionTests {
    /// The keys the sources may ask for: the header's constants for a power source's description and for the
    /// adapter's details, less the serial number keys. Taken from the header itself, not retyped.
    static let documentedKeys: Set<String> = [
        kIOPSPowerSourceIDKey, kIOPSPowerSourceStateKey, kIOPSCurrentCapacityKey, kIOPSMaxCapacityKey,
        kIOPSDesignCapacityKey, kIOPSNominalCapacityKey, kIOPSTimeToEmptyKey, kIOPSTimeToFullChargeKey,
        kIOPSIsChargingKey, kIOPSInternalFailureKey, kIOPSIsPresentKey, kIOPSVoltageKey, kIOPSCurrentKey,
        kIOPSTemperatureKey, kIOPSNameKey, kIOPSTypeKey, kIOPSTransportTypeKey, kIOPSVendorIDKey, kIOPSProductIDKey,
        kIOPSBatteryHealthKey, kIOPSBatteryHealthConditionKey, kIOPSBatteryFailureModesKey, kIOPSMaxErrKey,
        kIOPSIsChargedKey, kIOPSIsFinishingChargeKey,
        kIOPSPowerAdapterIDKey, kIOPSPowerAdapterWattsKey, kIOPSPowerAdapterRevisionKey, kIOPSPowerAdapterFamilyKey,
        kIOPSPowerAdapterCurrentKey, kIOPSPowerAdapterSourceKey,
    ]

    /// Records every key a description asks for.
    final class KeyLog {
        var asked: [String] = []

        func lookup(in dictionary: [String: Any]) -> PowerSourceValues {
            PowerSourceValues { key in
                self.asked.append(key)
                return dictionary[key]
            }
        }
    }

    @Test func `serial numbers are never asked for`() {
        let log = KeyLog()
        _ = PowerSourceDescription(log.lookup(in: BatteryFixtures.everyKey))
        _ = PowerAdapterFacts(log.lookup(in: BatteryFixtures.adapter))
        #expect(!log.asked.isEmpty)
        #expect(!log.asked.contains(kIOPSHardwareSerialNumberKey))
        #expect(!log.asked.contains(kIOPSPowerAdapterSerialNumberKey))
    }

    @Test func `every key asked for is one of the header's constants`() {
        let log = KeyLog()
        _ = PowerSourceDescription(log.lookup(in: BatteryFixtures.everyKey))
        _ = PowerAdapterFacts(log.lookup(in: BatteryFixtures.adapter))
        #expect(!log.asked.isEmpty)
        #expect(Set(log.asked).subtracting(Self.documentedKeys).isEmpty)
        #expect(!Self.documentedKeys.contains(kIOPSHardwareSerialNumberKey))
        #expect(!Self.documentedKeys.contains(kIOPSPowerAdapterSerialNumberKey))
    }

    @Test func `a battery's documented keys are read in the header's units`() {
        let battery = BatteryFixtures.battery(BatteryFixtures.everyKey)
        #expect(battery.kind == .internalBattery)
        #expect(battery.isPresent == true)
        #expect(battery.powerState == .battery)
        #expect(battery.currentCapacity == 72)
        #expect(battery.maxCapacity == 100)
        #expect(battery.minutesToEmpty == 254)
        #expect(battery.millivolts == 12650)
        #expect(battery.milliamperes == -1520)
        #expect(battery.designCapacity == 5000)
        #expect(battery.nominalCapacity == 4800)
        #expect(battery.health == .fair)
        #expect(battery.publishesHealth)
    }

    /// What a battery publishes for its health and condition, and what the source reads from it.
    struct HealthCase: Sendable, CustomTestStringConvertible {
        let health: String?
        let condition: String?
        let expected: BatteryHealth

        var testDescription: String {
            "\(health ?? "none"), \(condition ?? "none")"
        }
    }

    @Test(arguments: [
        HealthCase(health: "Good", condition: nil, expected: .good),
        HealthCase(health: "Poor", condition: nil, expected: .poor),
        HealthCase(health: "Good", condition: "Check Battery", expected: .checkBattery),
        HealthCase(health: nil, condition: "Permanent Battery Failure", expected: .permanentFailure),
    ])
    func `the condition wins over the health`(published: HealthCase) {
        var dictionary = BatteryFixtures.full
        dictionary["BatteryHealth"] = published.health
        dictionary["BatteryHealthCondition"] = published.condition
        #expect(BatteryFixtures.battery(dictionary).health == published.expected)
    }

    @Test func `a health the header does not list is published but not read`() {
        let battery = BatteryFixtures.battery(BatteryFixtures.full.with(["BatteryHealth": "Excellent"]))
        #expect(battery.health == nil)
        #expect(battery.publishesHealth)
    }

    @Test(arguments: [
        ("InternalBattery", PowerSourceDescription.Kind.internalBattery),
        ("UPS", .ups),
        ("Else", .other)
    ])
    func `the type is read`(type: String, kind: PowerSourceDescription.Kind) {
        #expect(BatteryFixtures.battery(BatteryFixtures.full.with(["Type": type])).kind == kind)
    }

    @Test func `a UPS's name is kept as observed text`() {
        let ups = BatteryFixtures.battery(BatteryFixtures.ups)
        #expect(ups.kind == .ups)
        #expect(ups.name == ObservedString("Example UPS"))
        #expect(!"\(String(describing: ups))".contains("Example UPS"))
    }

    @Test func `a missing type is no type, never a guess`() {
        #expect(BatteryFixtures.battery(BatteryFixtures.full.without("Type")).kind == nil)
    }

    @Test func `typed reads reject values of another type`() {
        let values = BatteryFixtures.values([
            "boolean": true, "integer": 3, "fraction": 2.5, "text": "on", "huge": UInt64.max,
        ])
        #expect(values.integer("integer") == 3)
        #expect(values.integer("boolean") == nil)
        #expect(values.integer("fraction") == nil)
        #expect(values.integer("text") == nil)
        #expect(values.integer("huge") == nil)
        #expect(values.integer("missing") == nil)
        #expect(values.boolean("boolean") == true)
        #expect(values.boolean("integer") == nil)
        #expect(values.text("text") == "on")
        #expect(values.text("integer") == nil)
    }
}
