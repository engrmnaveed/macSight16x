// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// The temperatures, in degrees Celsius, that a part of a computer can have. A figure outside it is not a
    /// temperature and is not shown. The bounds are wider than any source's own (docs/engineering/vitals/temperature.md
    /// §3), so what a source believes can always be written.
    static let temperatureRange = -50.0 ... 150.0

    /// Whether a figure in degrees Celsius can be a temperature inside a Mac.
    static func isPlausibleTemperature(_ celsius: Double) -> Bool {
        temperatureRange.contains(celsius)
    }

    /// A temperature in the system's unit, in whole degrees: 58 reads "58 °C", or "136 °F" where the locale uses
    /// Fahrenheit (copy guide §7).
    ///
    /// The person's own choice of unit in System Settings is part of the locale. Halves round away from zero. Zero
    /// degrees is a temperature like any other, so there is no "<1". A figure outside `temperatureRange` gives the
    /// placeholder.
    func temperature(celsius: Double) -> String {
        guard let degrees = wholeDegrees(celsius) else { return Self.placeholder }
        return "\(integer(degrees)) \(usesFahrenheit ? "°F" : "°C")"
    }

    /// `temperature(celsius:)` as VoiceOver reads it: "58 degrees Celsius", and below zero "minus 5 degrees Celsius".
    func spokenTemperature(celsius: Double) -> String {
        guard let degrees = wholeDegrees(celsius) else { return Self.placeholder }
        let size = degrees.magnitude
        let number = (degrees < 0 ? "minus " : "") + integer(Int64(size))
        return "\(number) \(size == 1 ? "degree" : "degrees") \(usesFahrenheit ? "Fahrenheit" : "Celsius")"
    }
}

extension SightFormatter {
    /// Whether the locale writes temperatures in Fahrenheit. Any other unit is written in Celsius.
    private var usesFahrenheit: Bool {
        UnitTemperature(forLocale: locale) == .fahrenheit
    }

    /// A temperature in whole degrees of the locale's unit, or `nil` when it cannot be right.
    private func wholeDegrees(_ celsius: Double) -> Int64? {
        guard Self.isPlausibleTemperature(celsius) else { return nil }
        let degrees = usesFahrenheit ? celsius * 9 / 5 + 32 : celsius
        // A whole number has no "-0", which Foundation would write for a figure just below zero.
        return Int64(exactly: degrees.rounded(.toNearestOrAwayFromZero))
    }
}
