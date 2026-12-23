// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// Temperatures in the system's unit (copy guide §7), whole degrees, as shown and as read.
struct SightFormatterTemperatureTests {
    /// A temperature in Celsius, and how it is written and read in one locale.
    struct Written: Sendable, CustomTestStringConvertible {
        let celsius: Double
        let shown: String
        let spoken: String

        var testDescription: String {
            "\(celsius)"
        }

        init(_ celsius: Double, _ shown: String, _ spoken: String) {
            self.celsius = celsius
            self.shown = shown
            self.spoken = spoken
        }
    }

    static let celsius = [
        Written(58, "58 °C", "58 degrees Celsius"), // the copy guide's (§8)
        Written(0, "0 °C", "0 degrees Celsius"),
        Written(-0.0, "0 °C", "0 degrees Celsius"),
        Written(-0.4, "0 °C", "0 degrees Celsius"),
        Written(0.4, "0 °C", "0 degrees Celsius"),
        Written(0.5, "1 °C", "1 degree Celsius"),
        Written(1, "1 °C", "1 degree Celsius"),
        Written(-1, "-1 °C", "minus 1 degree Celsius"),
        Written(-5.2, "-5 °C", "minus 5 degrees Celsius"),
        Written(57.49, "57 °C", "57 degrees Celsius"),
        Written(57.5, "58 °C", "58 degrees Celsius"),
        Written(100, "100 °C", "100 degrees Celsius"),
        Written(-50, "-50 °C", "minus 50 degrees Celsius"),
        Written(150, "150 °C", "150 degrees Celsius"),
    ]

    @Test(arguments: SightFormatterTemperatureTests.celsius)
    func `a temperature is whole degrees Celsius where the locale uses them`(item: Written) {
        let formatter = Fixture.formatter("en_GB")
        #expect(formatter.temperature(celsius: item.celsius) == item.shown)
        #expect(formatter.spokenTemperature(celsius: item.celsius) == item.spoken)
    }

    static let fahrenheit = [
        Written(58, "136 °F", "136 degrees Fahrenheit"),
        Written(0, "32 °F", "32 degrees Fahrenheit"),
        Written(-20, "-4 °F", "minus 4 degrees Fahrenheit"),
        Written(100, "212 °F", "212 degrees Fahrenheit"),
        Written(-17.8, "0 °F", "0 degrees Fahrenheit"),
        Written(37.5, "100 °F", "100 degrees Fahrenheit"), // 99.5
        Written(150, "302 °F", "302 degrees Fahrenheit"),
    ]

    @Test(arguments: SightFormatterTemperatureTests.fahrenheit)
    func `a temperature is whole degrees Fahrenheit where the locale uses them`(item: Written) {
        #expect(Fixture.usEnglish.temperature(celsius: item.celsius) == item.shown)
        #expect(Fixture.usEnglish.spokenTemperature(celsius: item.celsius) == item.spoken)
    }

    /// System Settings lets a person set the unit apart from the region, and the locale carries it.
    @Test func `the person's own unit stands above the region's, and any other unit reads in Celsius`() {
        #expect(Fixture.formatter("en_US@mu=celsius").temperature(celsius: 58) == "58 °C")
        #expect(Fixture.formatter("de_DE@mu=fahrenhe").temperature(celsius: 58) == "136 °F")
        #expect(Fixture.formatter("en_US@mu=kelvin").temperature(celsius: 58) == "58 °C")
    }

    @Test func `digits and the minus sign follow the locale and the unit stays as it is`() {
        #expect(Fixture.formatter("sv_SE").temperature(celsius: -5) == "\u{2212}5 °C")
        #expect(Fixture.formatter("sv_SE").spokenTemperature(celsius: -5) == "minus 5 degrees Celsius")
    }

    @Test(arguments: [
        -50.01, 150.01, -273.15, -9200, 1e9, .greatestFiniteMagnitude, .infinity, -.infinity, .nan,
    ] as [Double])
    func `a temperature that cannot be right shows the placeholder`(celsius: Double) {
        for formatter in [Fixture.usEnglish, Fixture.formatter("en_GB")] {
            #expect(formatter.temperature(celsius: celsius) == SightFormatter.placeholder)
            #expect(formatter.spokenTemperature(celsius: celsius) == SightFormatter.placeholder)
        }
        #expect(!SightFormatter.isPlausibleTemperature(celsius))
    }
}
