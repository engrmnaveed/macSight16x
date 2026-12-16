// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// Watts as System has written them since B16 and B17: one decimal, "<0.1 W" for a power above none that rounds to
/// none, "0 W" for none, and the placeholder from `SightFormatter.powerLimit` up.
struct SightFormatterPowerTests {
    /// A power, as shown and as read.
    struct Written: Sendable, CustomTestStringConvertible {
        let watts: Double
        let shown: String
        let spoken: String

        var testDescription: String {
            "\(watts)"
        }

        init(_ watts: Double, _ shown: String, _ spoken: String) {
            self.watts = watts
            self.shown = shown
            self.spoken = spoken
        }
    }

    static let written = [
        Written(0, "0 W", "0 watts"),
        Written(-0.0, "0 W", "0 watts"),
        Written(.leastNonzeroMagnitude, "<0.1 W", "less than 0.1 watts"),
        Written(0.01, "<0.1 W", "less than 0.1 watts"),
        Written(0.049, "<0.1 W", "less than 0.1 watts"),
        Written(0.0499999, "<0.1 W", "less than 0.1 watts"),
        Written(0.05, "0.1 W", "0.1 watts"), // half a tenth rounds up
        Written(0.1, "0.1 W", "0.1 watts"),
        Written(1.4, "1.4 W", "1.4 watts"),
        Written(9.94, "9.9 W", "9.9 watts"),
        Written(9.95, "10.0 W", "10.0 watts"),
        Written(14.2, "14.2 W", "14.2 watts"),
        Written(99.94, "99.9 W", "99.9 watts"),
        Written(99.95, "100.0 W", "100.0 watts"),
        Written(500, "500.0 W", "500.0 watts"),
        Written(999.9, "999.9 W", "999.9 watts"),
        Written(999.94, "999.9 W", "999.9 watts"), // the longest figure
    ]

    @Test(arguments: SightFormatterPowerTests.written)
    func `watts are one decimal and never read as none when there is some`(item: Written) {
        #expect(Fixture.usEnglish.watts(item.watts) == item.shown)
        #expect(Fixture.usEnglish.spokenWatts(item.watts) == item.spoken)
    }

    /// From 999.95 W up (it would round to "1,000.0 W"), below none, or not a number.
    @Test(arguments: [
        999.95, 999.96, 1000, 1e9, .greatestFiniteMagnitude, .infinity, -.infinity, .nan, -0.01, -1,
    ] as [Double])
    func `a power that cannot be right shows the placeholder`(watts: Double) {
        #expect(Fixture.usEnglish.watts(watts) == SightFormatter.placeholder)
        #expect(Fixture.usEnglish.spokenWatts(watts) == SightFormatter.placeholder)
        #expect(!SightFormatter.isPlausiblePower(watts))
    }

    @Test func `the limit is the first power that is not shown`() {
        #expect(SightFormatter.powerLimit == 999.95)
        #expect(SightFormatter.isPlausiblePower(0))
        #expect(SightFormatter.isPlausiblePower(999.94))
        #expect(!SightFormatter.isPlausiblePower(SightFormatter.powerLimit))
    }

    @Test func `the decimal follows the locale and the unit stays as it is`() {
        #expect(Fixture.formatter("de_DE").watts(14.2) == "14,2 W")
        #expect(Fixture.formatter("de_DE").spokenWatts(0.04) == "less than 0,1 watts")
        #expect(Fixture.formatter("fr_FR").watts(999.9) == "999,9 W")
    }
}
