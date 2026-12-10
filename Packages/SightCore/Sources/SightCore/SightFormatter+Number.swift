// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A load average with two decimals, as the system's own tools print it: "2.41" (copy guide §7).
    ///
    /// Halves round up. A negative or non-finite value, or one of more than 15 digits before the
    /// point, gives the placeholder.
    func loadAverage(_ value: Double) -> String {
        guard value.isFinite, value >= 0, value < Self.largestLoad else { return Self.placeholder }
        // Hundredths are rounded here, halves up, so the locale's style only places the separator.
        let hundredths = (value * 100).rounded(.toNearestOrAwayFromZero)
        guard let whole = Int64(exactly: hundredths) else { return Self.placeholder }
        let decimal = Decimal(sign: .plus, exponent: -2, significand: Decimal(whole))
        return decimal.formatted(Decimal.FormatStyle(locale: locale).precision(.fractionLength(2)))
    }

    /// A count of things, with the locale's grouping: "214", "1,450". A negative count gives the
    /// placeholder.
    func count(_ value: Int) -> String {
        value >= 0 ? integer(Int64(value)) : Self.placeholder
    }
}

extension SightFormatter {
    /// The first load average too large to show: 16 digits before the point.
    private static let largestLoad = 1e15
}
