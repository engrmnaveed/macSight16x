// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// The power from which a figure cannot be right: no process draws a kilowatt, and one that would round to
    /// "1,000.0 W" is not shown either, so the longest figure is "999.9 W".
    static let powerLimit = 999.95

    /// Whether a power in watts can be right: finite, not below none, and below `powerLimit`.
    static func isPlausiblePower(_ watts: Double) -> Bool {
        watts.isFinite && watts >= 0 && watts < powerLimit
    }

    /// A power in watts with one decimal: 14.2 reads "14.2 W".
    ///
    /// Tenths are rounded halves up. A power above none that rounds to none reads "<0.1 W", so a small power is never
    /// shown as none; none reads "0 W". A negative or non-finite power, or one from `powerLimit` up, gives the
    /// placeholder (copy guide §7, proposed).
    func watts(_ value: Double) -> String {
        guard let tenths = tenthsOfWatt(value) else { return Self.placeholder }
        if value == 0 {
            return "\(count(0)) W"
        }
        if tenths < 1 {
            return "<\(oneDecimal(tenths: 1)) W"
        }
        return "\(oneDecimal(tenths: tenths)) W"
    }

    /// `watts(_:)` as VoiceOver reads it: "14.2 watts", and "<0.1 W" in words, "less than 0.1 watts".
    func spokenWatts(_ value: Double) -> String {
        guard let tenths = tenthsOfWatt(value) else { return Self.placeholder }
        if value == 0 {
            return "\(count(0)) watts"
        }
        if tenths < 1 {
            return "less than \(oneDecimal(tenths: 1)) watts"
        }
        return "\(oneDecimal(tenths: tenths)) watts"
    }
}

extension SightFormatter {
    /// A power in whole tenths of a watt, rounded halves up, or `nil` when it cannot be right.
    private func tenthsOfWatt(_ value: Double) -> Int64? {
        guard Self.isPlausiblePower(value),
              let tenths = Int64(exactly: (value * 10).rounded(.toNearestOrAwayFromZero))
        else { return nil }
        return tenths
    }

    /// A number of tenths written with one decimal in the locale's form ("14.2", "14,2"), without grouping.
    private func oneDecimal(tenths: Int64) -> String {
        let value = Decimal(sign: .plus, exponent: -1, significand: Decimal(tenths))
        return value.formatted(Decimal.FormatStyle(locale: locale).precision(.fractionLength(1)))
    }
}
