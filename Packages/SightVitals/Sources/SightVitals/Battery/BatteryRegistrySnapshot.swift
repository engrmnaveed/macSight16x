// SPDX-License-Identifier: Apache-2.0

/// What the battery's entry in the I/O registry says, from the few keys the project allows and no other
/// (docs/decisions.md #42 A and #59).
///
/// The keys are not documented, so each can be missing or change its meaning in any macOS release. A property is `nil`
/// when the entry does not publish its key, or publishes it with another type. The entry also holds keys that identify
/// the battery; nothing here asks for them.
struct BatteryRegistrySnapshot: Sendable, Equatable {
    /// The keys read, at the entry's top level and inside its two dictionaries.
    private enum Key {
        static let cycleCount = "CycleCount"
        static let voltage = "Voltage"
        static let batteryData = "BatteryData"
        static let nominalCapacity = "NominalChargeCapacity"
        static let designCapacity = "DesignCapacity"
        static let telemetry = "PowerTelemetryData"
        static let systemLoad = "SystemLoad"
    }

    /// How many charge cycles the battery has been through.
    let cycleCount: Int?
    /// The battery's voltage, in millivolts.
    let millivolts: Int?
    /// The full charge capacity the battery is rated at now, in the same unit as `designCapacity`.
    let nominalCapacity: Int?
    /// The full charge capacity the battery was made for.
    let designCapacity: Int?
    /// The power the whole Mac draws, in milliwatts.
    let systemLoadMilliwatts: Int?

    /// Reads the allowed keys of the entry.
    init(_ values: PowerSourceValues) {
        cycleCount = values.integer(Key.cycleCount)
        millivolts = values.integer(Key.voltage)
        let data = values.dictionary(Key.batteryData)
        nominalCapacity = data?.integer(Key.nominalCapacity)
        designCapacity = data?.integer(Key.designCapacity)
        systemLoadMilliwatts = values.dictionary(Key.telemetry)?.integer(Key.systemLoad)
    }
}
