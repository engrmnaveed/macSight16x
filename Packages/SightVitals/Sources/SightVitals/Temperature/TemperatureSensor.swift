// SPDX-License-Identifier: Apache-2.0

/// One temperature sensor that belongs to a part the project reads. Its name has done its work once the part is known,
/// and is not kept.
struct TemperatureSensor: Sendable {
    /// What is asked of the HID event system, and nothing else is (docs/engineering/spikes/S2-sensors.md §4.2 and §10).
    /// None of it is documented.
    private enum Asked {
        /// The usage page and usage Apple's temperature sensors are listed under.
        static let services = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5]
        /// The property that holds a sensor's name.
        static let name = "Product"
        /// The kind of event that carries a temperature.
        static let temperature: Int64 = 15
        /// The field of that event that holds it, in degrees Celsius: the event's type in the upper half.
        static let degrees = Int32(temperature) << 16
    }

    let part: TemperaturePart
    private let service: HIDService

    /// Lists this Mac's temperature sensors and keeps those whose names are in the table. Reads no temperature.
    static func named(from find: HIDEventSystem.Finder) -> [TemperatureSensor] {
        (find(Asked.services) ?? []).compactMap { service in
            guard let name = service.text(Asked.name), let part = TemperaturePart(sensorNamed: name) else { return nil }
            return TemperatureSensor(part: part, service: service)
        }
    }

    /// The temperature in degrees Celsius now, or `nil` when the sensor gives none, or one its part cannot have. Waits
    /// on the hardware, for about a millisecond.
    ///
    /// Exactly zero is taken for none: the system's function always gives a number, and has no other way to say that
    /// there is none.
    func celsius() -> Double? {
        guard let value = service.value(Asked.temperature, Asked.degrees), value != 0, part.plausible.contains(value)
        else { return nil }
        return value
    }
}
