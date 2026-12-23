// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// Fan speeds: revolutions per minute, and "Off" for a fan that stands still.
struct SightFormatterFanSpeedTests {
    /// A speed, as shown and as read.
    struct Written: Sendable, CustomTestStringConvertible {
        let speed: Double
        let shown: String
        let spoken: String

        var testDescription: String {
            "\(speed)"
        }

        init(_ speed: Double, _ shown: String, _ spoken: String) {
            self.speed = speed
            self.shown = shown
            self.spoken = spoken
        }
    }

    static let written = [
        Written(0, "Off", "off"),
        Written(-0.0, "Off", "off"), // the keys can give one, and Foundation would write "-0"
        Written(.leastNonzeroMagnitude, "<1 rpm", "less than 1 revolution per minute"),
        Written(0.49, "<1 rpm", "less than 1 revolution per minute"),
        Written(0.5, "1 rpm", "1 revolution per minute"),
        Written(1, "1 rpm", "1 revolution per minute"),
        Written(2, "2 rpm", "2 revolutions per minute"),
        Written(999.5, "1,000 rpm", "1,000 revolutions per minute"),
        Written(2317, "2,317 rpm", "2,317 revolutions per minute"),
        Written(2349.6, "2,350 rpm", "2,350 revolutions per minute"),
        Written(10000, "10,000 rpm", "10,000 revolutions per minute"), // the longest figure
    ]

    @Test(arguments: SightFormatterFanSpeedTests.written)
    func `a fan's speed is whole revolutions, and a fan that stands still is off`(item: Written) {
        #expect(Fixture.usEnglish.fanSpeed(revolutionsPerMinute: item.speed) == item.shown)
        #expect(Fixture.usEnglish.spokenFanSpeed(revolutionsPerMinute: item.speed) == item.spoken)
    }

    @Test(arguments: [
        -0.01, -1, 10000.01, 65535, 1e9, .greatestFiniteMagnitude, .infinity, -.infinity, .nan,
    ] as [Double])
    func `a speed that cannot be right shows the placeholder`(speed: Double) {
        #expect(Fixture.usEnglish.fanSpeed(revolutionsPerMinute: speed) == SightFormatter.placeholder)
        #expect(Fixture.usEnglish.spokenFanSpeed(revolutionsPerMinute: speed) == SightFormatter.placeholder)
        #expect(!SightFormatter.isPlausibleFanSpeed(speed))
    }

    @Test func `grouping follows the locale and the unit stays as it is`() {
        #expect(Fixture.formatter("de_DE").fanSpeed(revolutionsPerMinute: 2350) == "2.350 rpm")
    }
}
