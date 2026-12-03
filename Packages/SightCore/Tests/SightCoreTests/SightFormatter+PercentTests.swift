// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct SightFormatterPercentTests {
    /// Every percentage in the copy guide (vitals in §8), and the edges. No decimals; halves
    /// round up. Values over 100% are valid: one process can use more than one core.
    @Test(arguments: [
        (0.23, "23%"), // CPU
        (0.31, "31%"), // performance cores
        (0.09, "9%"), // efficiency cores
        (0.61, "61%"), // memory
        (0.78, "78%"), // battery
        (0.12, "12%"), // GPU
        (0, "0%"),
        (-0.0, "0%"),
        (0.004, "0%"),
        (0.125, "13%"),
        (0.375, "38%"),
        (0.9949, "99%"),
        (1, "100%"),
        (2.5, "250%"),
        (10000, "1,000,000%"),
    ] as [(Double, String)])
    func `percentages`(fraction: Double, expected: String) {
        #expect(Fixture.usEnglish.percent(fraction: fraction) == expected)
    }

    @Test(arguments: [-0.01, -1, .nan, .infinity, -.infinity] as [Double])
    func `invalid fractions show the placeholder`(fraction: Double) {
        #expect(Fixture.usEnglish.percent(fraction: fraction) == SightFormatter.placeholder)
    }

    @Test func `sign placement follows the locale`() {
        #expect(Fixture.formatter("fr_FR").percent(fraction: 0.23) == "23\u{00A0}%")
        #expect(Fixture.formatter("de_DE").percent(fraction: 0.23) == "23\u{00A0}%")
    }
}
