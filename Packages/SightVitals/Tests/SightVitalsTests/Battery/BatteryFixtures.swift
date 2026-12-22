// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals

/// Power source dictionaries with the keys and value types a recent Apple-silicon MacBook publishes, and made-up
/// values. They hold no serial number: the real dictionaries do, under a key the source never reads, and the tests
/// check that it is never asked for.
enum BatteryFixtures {
    /// The internal battery, on its adapter and full, with the keys such a Mac publishes: no voltage, no health, no
    /// design capacity. Undocumented keys it also publishes are included, to show they are ignored.
    static var full: [String: Any] {
        [
            "Battery Provides Time Remaining": true,
            "Current": 0,
            "Current Capacity": 100,
            "DesignCycleCount": 1000,
            "Is Charged": true,
            "Is Charging": false,
            "Is Present": true,
            "LPM Active": false,
            "Max Capacity": 100,
            "Name": "InternalBattery-0",
            "Power Source ID": 4_200_001,
            "Power Source State": "AC Power",
            "Time to Empty": 0,
            "Time to Full Charge": 0,
            "Transport Type": "Internal",
            "Type": "InternalBattery",
        ]
    }

    /// Running on the battery, discharging.
    static var onBattery: [String: Any] {
        full.with([
            "Current": -1520,
            "Current Capacity": 72,
            "Is Charged": false,
            "Power Source State": "Battery Power",
            "Time to Empty": 254,
        ])
    }

    /// On the adapter, charging.
    static var charging: [String: Any] {
        full.with([
            "Current": 2870,
            "Current Capacity": 41,
            "Is Charged": false,
            "Is Charging": true,
            "Time to Full Charge": 83,
        ])
    }

    /// On the adapter, neither charging nor full, as when charging is held at 80%.
    static var notCharging: [String: Any] {
        full.with(["Current Capacity": 80, "Is Charged": false])
    }

    /// Just unplugged: macOS is still estimating the time to empty.
    static var estimatingEmpty: [String: Any] {
        onBattery.with(["Time to Empty": -1])
    }

    /// Just plugged in: macOS is still estimating the time to full.
    static var estimatingFull: [String: Any] {
        charging.with(["Time to Full Charge": -1])
    }

    /// A battery that publishes every documented key this source reads, as the header describes them.
    static var everyKey: [String: Any] {
        onBattery.with([
            "BatteryHealth": "Fair",
            "DesignCapacity": 5000,
            "Nominal Capacity": 4800,
            "Voltage": 12650,
        ])
    }

    /// A source of a type the header does not document. The documented call lists no accessories on the Mac the other
    /// fixtures follow; this one is made up, to show that such a source is ignored.
    static var otherType: [String: Any] {
        [
            "Current Capacity": 64,
            "Is Present": true,
            "Max Capacity": 100,
            "Name": "Example Mouse",
            "Power Source ID": 4_200_002,
            "Power Source State": "Battery Power",
            "Transport Type": "Bluetooth",
            "Type": "Accessory Source",
        ]
    }

    /// A UPS, with the documented type and transport.
    static var ups: [String: Any] {
        [
            "Current Capacity": 90,
            "Is Present": true,
            "Max Capacity": 100,
            "Name": "Example UPS",
            "Power Source ID": 4_200_003,
            "Power Source State": "AC Power",
            "Transport Type": "USB",
            "Type": "UPS",
        ]
    }

    /// A 65 W adapter, with the documented keys and two undocumented ones such an adapter also reports.
    static var adapter: [String: Any] {
        [
            "AdapterID": 0,
            "AdapterVoltage": 20000,
            "Current": 3250,
            "FamilyCode": 7,
            "IsWireless": false,
            "Watts": 65,
        ]
    }

    /// A battery's registry entry, with made-up values: the keys the project allows (docs/engineering/vitals/battery.md
    /// §2), and beside them some it does not, which nothing may ask for.
    static var registry: [String: Any] {
        [
            "Amperage": -1100,
            "BatteryData": [
                "DesignCapacity": 5000,
                "NominalChargeCapacity": 4600,
                "Serial": "MADE-UP-SERIAL",
            ] as [String: Any],
            "CycleCount": 37,
            "MaxCapacity": 100,
            "PowerTelemetryData": [
                "BatteryPower": 11900,
                "SystemLoad": 11300,
                "SystemPowerIn": 0,
            ],
            "Serial": "MADE-UP-SERIAL",
            "Temperature": 3010,
            "Voltage": 12810,
        ]
    }

    /// What is read from a registry entry's fixture.
    static func registrySnapshot(_ entry: [String: Any]) -> BatteryRegistrySnapshot {
        BatteryRegistrySnapshot(values(entry))
    }

    /// A snapshot of these dictionaries, read through the same code as the system's. The registry entry, when there is
    /// one, is added as the live read adds it.
    static func snapshot(
        _ sources: [[String: Any]],
        providing: String? = "AC Power",
        adapter: [String: Any]? = adapter,
        lowPowerMode: Bool = false,
        registry: [String: Any]? = nil
    ) -> PowerSourcesSnapshot {
        PowerSourcesSnapshot(
            sources: sources.map { PowerSourceDescription(values($0)) },
            supply: providing.flatMap(PowerSourcesReader.supply(of:)),
            adapter: adapter.map { PowerAdapterFacts(values($0)) },
            isLowPowerModeEnabled: lowPowerMode
        )
        .addingRegistry { registry.map(registrySnapshot) }
    }

    /// Typed reads of a fixture dictionary.
    static func values(_ dictionary: [String: Any]) -> PowerSourceValues {
        PowerSourceValues { dictionary[$0] }
    }

    /// The battery in a fixture.
    static func battery(_ dictionary: [String: Any]) -> PowerSourceDescription {
        PowerSourceDescription(values(dictionary))
    }
}

extension [String: Any] {
    /// This dictionary with some values replaced or added.
    func with(_ changes: [String: Any]) -> [String: Any] {
        merging(changes) { _, new in new }
    }

    /// This dictionary without some keys.
    func without(_ keys: String...) -> [String: Any] {
        filter { !keys.contains($0.key) }
    }
}
