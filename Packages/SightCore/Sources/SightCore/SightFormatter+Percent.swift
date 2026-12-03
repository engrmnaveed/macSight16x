// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A share as a whole percentage: 0.23 reads "23%".
    ///
    /// The percentage is rounded to a whole number first, halves up. Over 1 is allowed (one
    /// process can use more than one core). A negative, non-finite or out-of-range fraction gives
    /// the placeholder.
    func percent(fraction: Double) -> String {
        guard fraction.isFinite, fraction >= 0,
              let whole = Int64(exactly: (fraction * 100).rounded(.toNearestOrAwayFromZero))
        else { return Self.placeholder }
        return IntegerFormatStyle<Int64>.Percent(locale: locale).format(whole)
    }
}
