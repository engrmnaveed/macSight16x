// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A share as a whole percentage: 0.23 reads "23%".
    ///
    /// The percentage is rounded to a whole number first, halves up. Over 1 is allowed (one
    /// process can use more than one core). A negative or non-finite fraction, or a percentage of
    /// more than 15 digits, gives the placeholder.
    func percent(fraction: Double) -> String {
        guard fraction.isFinite, fraction >= 0,
              let whole = Int64(exactly: (fraction * 100).rounded(.toNearestOrAwayFromZero)),
              whole <= Self.largestPercent
        else { return Self.placeholder }
        return IntegerFormatStyle<Int64>.Percent(locale: locale).format(whole)
    }
}

extension SightFormatter {
    /// The largest whole percentage shown. Every whole number up to 15 digits is exact as a
    /// `Double`, so its text is the same whichever way the installed Foundation formats it.
    private static let largestPercent: Int64 = 999_999_999_999_999
}
