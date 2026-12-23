// SPDX-License-Identifier: Apache-2.0

/// A part of the Mac whose temperature is read, and the one table that says which sensors belong to it.
///
/// Sensor names are not documented and differ from chip to chip, so the table holds only names seen on a real Mac
/// (docs/engineering/spikes/S2-sensors.md §4.2) that say which part they measure. A sensor with any other name is never
/// read (docs/decisions.md #42 B and E). To add a name, record it from a real Mac first.
enum TemperaturePart: Sendable, CaseIterable {
    case die
    case battery
    case ssd

    private enum SensorName {
        /// This name and no other.
        case exactly(String)
        /// This text followed by a number of one to three digits and nothing else.
        case numbered(String)

        func matches(_ name: String) -> Bool {
            switch self {
            case let .exactly(text):
                return name == text
            case let .numbered(text):
                guard name.hasPrefix(text) else { return false }
                let number = name.dropFirst(text.count).utf8
                return (1 ... 3).contains(number.count) && number.allSatisfy { (48 ... 57).contains($0) }
            }
        }
    }

    private static let sensors: [(name: SensorName, part: TemperaturePart)] = [
        (.numbered("PMU tdie"), .die),
        (.exactly("gas gauge battery"), .battery),
        (.exactly("NAND CH0 temp"), .ssd),
    ]

    /// The temperatures this part of a Mac can have, in degrees Celsius. The sensors are not documented, so one can
    /// come to say something else, and some do already: S2 §4.2 saw 24 give a figure thousands of degrees below zero.
    /// A figure outside the range is not a temperature and is dropped, never cut to fit. The reasons for each bound
    /// are in docs/engineering/vitals/temperature.md §3.
    var plausible: ClosedRange<Double> {
        switch self {
        // A processor switches the computer off well before this.
        case .die: -20 ... 130
        // Lithium cells begin to break down at about 80 degrees.
        case .battery: -20 ... 80
        // The flash memory in a computer is rated for 70 to 85 degrees.
        case .ssd: -20 ... 100
        }
    }

    /// The part a sensor of this name measures, or `nil` when the table does not have the name.
    init?(sensorNamed name: String) {
        guard let match = Self.sensors.first(where: { $0.name.matches(name) }) else { return nil }
        self = match.part
    }
}
