// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct SightFormatterNumberTests {
    /// A load average with two decimals, as the system's own tools print it: "2.41" (A7a, copy guide §7). Halves
    /// round up.
    @Test(arguments: [
        (2.41, "2.41"), // the copy guide's sample load, §8
        (2.18, "2.18"),
        (0, "0.00"),
        (-0.0, "0.00"),
        (0.125, "0.13"),
        (0.004, "0.00"),
        (12.5, "12.50"),
        (1234.5, "1,234.50"),
    ] as [(Double, String)])
    func `load averages`(value: Double, expected: String) {
        #expect(Fixture.usEnglish.loadAverage(value) == expected)
    }

    /// Negative, not a number, infinite, or more than 15 digits before the point.
    @Test(arguments: [-0.01, -1, .nan, .infinity, -.infinity, 1e15, .greatestFiniteMagnitude] as [Double])
    func `invalid load averages show the placeholder`(value: Double) {
        #expect(Fixture.usEnglish.loadAverage(value) == SightFormatter.placeholder)
    }

    @Test func `the decimal separator follows the locale`() {
        #expect(Fixture.formatter("de_DE").loadAverage(2.41) == "2,41")
    }

    /// A count of things, with the locale's grouping: "214", "1,450".
    @Test(arguments: [(0, "0"), (1, "1"), (214, "214"), (1450, "1,450"), (Int.max, "9,223,372,036,854,775,807")])
    func `counts`(value: Int, expected: String) {
        #expect(Fixture.usEnglish.count(value) == expected)
    }

    @Test(arguments: [-1, Int.min])
    func `negative counts show the placeholder`(value: Int) {
        #expect(Fixture.usEnglish.count(value) == SightFormatter.placeholder)
    }

    @Test func `grouping follows the locale`() {
        #expect(Fixture.formatter("de_DE").count(1450) == "1.450")
    }
}
