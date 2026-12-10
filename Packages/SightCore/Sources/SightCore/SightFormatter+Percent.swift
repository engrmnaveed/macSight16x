// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A share as a whole percentage: 0.23 reads "23%".
    ///
    /// The percentage is rounded to a whole number first, halves up. A share above zero that
    /// rounds to zero reads "<1%", so a small share is never shown as none (copy guide §7). Over 1
    /// is allowed (one process can use more than one core). A negative or non-finite fraction, or
    /// a percentage of more than 15 digits, gives the placeholder.
    func percent(fraction: Double) -> String {
        guard let whole = wholePercent(fraction) else { return Self.placeholder }
        let style = IntegerFormatStyle<Int64>.Percent(locale: locale)
        return isUnderOnePercent(fraction, whole) ? "<" + style.format(1) : style.format(whole)
    }

    /// `percent(fraction:)` as VoiceOver reads it: "<1%" in words, "less than 1%".
    func spokenPercent(fraction: Double) -> String {
        guard let whole = wholePercent(fraction) else { return Self.placeholder }
        let style = IntegerFormatStyle<Int64>.Percent(locale: locale)
        return isUnderOnePercent(fraction, whole) ? "less than " + style.format(1) : style.format(whole)
    }
}

extension SightFormatter {
    /// The largest whole percentage shown. Every whole number up to 15 digits is exact as a
    /// `Double`, so its text is the same whichever way the installed Foundation formats it.
    private static let largestPercent: Int64 = 999_999_999_999_999

    /// A share as a whole percentage, rounded halves up, or `nil` when it cannot be shown.
    private func wholePercent(_ fraction: Double) -> Int64? {
        guard fraction.isFinite, fraction >= 0,
              let whole = Int64(exactly: (fraction * 100).rounded(.toNearestOrAwayFromZero)),
              whole <= Self.largestPercent
        else { return nil }
        return whole
    }

    /// Whether a share is above zero but rounds to no percent at all.
    private func isUnderOnePercent(_ fraction: Double, _ whole: Int64) -> Bool {
        whole == 0 && fraction > 0
    }
}
