// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct PowerSourceDescriptionTests {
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
        #expect(!log.asked.contains("Hardware Serial Number"))
        #expect(!log.asked.contains("SerialNumber"))
    }

    @Test func `only documented keys are asked for`() {
        let log = KeyLog()
        _ = PowerSourceDescription(log.lookup(in: BatteryFixtures.full))
        _ = PowerAdapterFacts(log.lookup(in: BatteryFixtures.adapter))
        for undocumented in ["Battery Provides Time Remaining", "DesignCycleCount", "LPM Active", "AdapterVoltage"] {
            #expect(!log.asked.contains(undocumented))
        }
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

    @Test func `an accessory's name is kept as observed text`() {
        let accessory = BatteryFixtures.battery(BatteryFixtures.accessory)
        #expect(accessory.kind == .other)
        #expect(accessory.name == ObservedString("Example Mouse"))
        #expect(!"\(String(describing: accessory))".contains("Example Mouse"))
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
