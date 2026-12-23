// SPDX-License-Identifier: Apache-2.0

/// One temperature sensor that belongs to a part the project reads. Its name has done its work once the part is known,
/// and is not kept.
struct TemperatureSensor: Sendable {
    /// What is asked of the HID event system, and nothing else is (docs/engineering/spikes/S2-sensors.md §4.2 and §10).
    /// None of these values is documented.
    private enum Asked {
        /// The usage page and usage Apple's temperature sensors are listed under.
        static let usagePage: UInt32 = 0xFF00
        static let usage: UInt32 = 5
        /// The services to list: those whose first usage is that one.
        static let services = ["PrimaryUsagePage": Int(usagePage), "PrimaryUsage": Int(usage)]
        /// The property that holds a sensor's name.
        static let name = "Product"
        /// The kind of event that carries a temperature.
        static let temperature: Int64 = 15
        /// The field of that event that holds it, in degrees Celsius: the event's type in the upper half.
        static let degrees = Int32(temperature) << 16
    }

    let part: TemperaturePart
    /// Tells this sensor from every other, in this list and in a later one. Names do not: they repeat.
    let id: UInt64
    private let service: HIDService

    /// Lists this Mac's temperature sensors and keeps those whose names are in the table. Reads no temperature.
    ///
    /// Keyboards and pointers are services too. The list is asked for without them, but nothing says that this was
    /// heeded, so each service must first be a temperature sensor by its usage. One that is not is asked for nothing,
    /// not even its name. A sensor that has no identifier is passed over: nothing could tell whether it is the one that
    /// answered before.
    static func named(from find: HIDEventSystem.Finder) -> [TemperatureSensor] {
        (find(Asked.services) ?? []).compactMap { service in
            guard service.conforms(Asked.usagePage, Asked.usage), let name = service.text(Asked.name),
                  let part = TemperaturePart(sensorNamed: name), let id = service.identifier() else { return nil }
            return TemperatureSensor(part: part, id: id, service: service)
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
