// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What System writes for a power, pinned over its whole range and edges before the rule moved into `SightFormatter`
/// (`SightFormatter+PowerTests`), so B16 and B17 cannot change by a character.
struct SystemWattsTests {
    private let formatter = FixedRendering.formatter

    /// (watts, as shown, as read), from none to the last figure that fits its column.
    private static let written: [(Double, String, String)] = [
        (0, "0 W", "0 watts"),
        (-0.0, "0 W", "0 watts"),
        (.leastNonzeroMagnitude, "<0.1 W", "less than 0.1 watts"),
        (0.01, "<0.1 W", "less than 0.1 watts"),
        (0.049, "<0.1 W", "less than 0.1 watts"),
        (0.0499999, "<0.1 W", "less than 0.1 watts"),
        (0.05, "0.1 W", "0.1 watts"),
        (0.1, "0.1 W", "0.1 watts"),
        (1.4, "1.4 W", "1.4 watts"),
        (9.94, "9.9 W", "9.9 watts"),
        (9.95, "10.0 W", "10.0 watts"),
        (14.2, "14.2 W", "14.2 watts"),
        (99.94, "99.9 W", "99.9 watts"),
        (99.95, "100.0 W", "100.0 watts"),
        (500, "500.0 W", "500.0 watts"),
        (999.9, "999.9 W", "999.9 watts"),
        (999.94, "999.9 W", "999.9 watts"),
    ]

    @Test(arguments: SystemWattsTests.written)
    func `a power is written and read as today`(watts: Double, shown: String, spoken: String) throws {
        let written = try #require(SystemWatts.written(watts, formatter: formatter))
        #expect(written.0 == .text(shown))
        #expect(written.1 == spoken)
    }

    /// From 999.95 W up, and below none or not a number, a power cannot be right: nothing is written.
    @Test(arguments: [999.95, 999.96, 1000, 1e9, .infinity, -.infinity, .nan, -0.01, -0.1, -1])
    func `a power that cannot be right is not written`(watts: Double) {
        #expect(SystemWatts.written(watts, formatter: formatter) == nil)
    }
}
