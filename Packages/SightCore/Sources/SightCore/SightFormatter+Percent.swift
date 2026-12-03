// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A share as a whole percentage: 0.23 reads "23%".
    ///
    /// No decimals, and halves round up. Over 1 is allowed (one process can use more than one
    /// core). A negative or non-finite fraction gives the placeholder.
    func percent(fraction: Double) -> String {
        guard fraction.isFinite, fraction >= 0 else { return Self.placeholder }
        let value = fraction == 0 ? 0 : fraction // Turns -0.0 into 0, so it never reads "-0%".
        let style = FloatingPointFormatStyle<Double>.Percent(locale: locale)
            .precision(.fractionLength(0))
            .rounded(rule: .toNearestOrAwayFromZero)
        return value.formatted(style)
    }
}
