// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct SightFormatterPercentTests {
    /// Every percentage in the copy guide (vitals in §8), and the edges. No decimals; halves
    /// round up. Values over 100% are valid: one process can use more than one core. A share above
    /// zero that rounds to zero reads "<1%", as a rate under 1 KB/s reads "<1 KB/s" (§7).
    @Test(arguments: [
        (0.23, "23%"), // CPU
        (0.31, "31%"), // performance cores
        (0.09, "9%"), // efficiency cores
        (0.61, "61%"), // memory
        (0.78, "78%"), // battery
        (0.12, "12%"), // GPU
        (0, "0%"),
        (-0.0, "0%"),
        (0.004, "<1%"),
        (0.0049, "<1%"),
        (1e-12, "<1%"),
        (.leastNonzeroMagnitude, "<1%"),
        (0.005, "1%"), // half a percent rounds up
        (0.125, "13%"),
        (0.375, "38%"),
        (0.9949, "99%"),
        (1, "100%"),
        (2.5, "250%"),
        (10000, "1,000,000%"),
        (1_000_000_000_000, "100,000,000,000,000%"),
        (9_999_999_999_999, "999,999,999,999,900%"), // 15 digits, the most shown
    ] as [(Double, String)])
    func `percentages`(fraction: Double, expected: String) {
        #expect(Fixture.usEnglish.percent(fraction: fraction) == expected)
    }

    /// Negative, not a number, infinite, or a whole percentage of more than 15 digits.
    @Test(arguments: [-0.01, -1, .nan, .infinity, -.infinity, 1e13, 9e16, 1e17, .greatestFiniteMagnitude] as [Double])
    func `invalid fractions show the placeholder`(fraction: Double) {
        #expect(Fixture.usEnglish.percent(fraction: fraction) == SightFormatter.placeholder)
    }

    @Test func `sign placement follows the locale`() {
        #expect(Fixture.formatter("fr_FR").percent(fraction: 0.23) == "23\u{00A0}%")
        #expect(Fixture.formatter("de_DE").percent(fraction: 0.23) == "23\u{00A0}%")
        #expect(Fixture.formatter("fr_FR").percent(fraction: 0.001) == "<1\u{00A0}%")
    }

    /// VoiceOver reads what is shown, with "<1%" in words, since "<" is not reliably spoken.
    @Test(arguments: [
        (0.23, "23%"),
        (0, "0%"),
        (0.004, "less than 1%"),
        (0.005, "1%"),
        (-0.01, SightFormatter.placeholder),
        (.nan, SightFormatter.placeholder),
    ] as [(Double, String)])
    func `spoken percentages`(fraction: Double, expected: String) {
        #expect(Fixture.usEnglish.spokenPercent(fraction: fraction) == expected)
    }
}
