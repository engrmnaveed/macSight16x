// SPDX-License-Identifier: Apache-2.0

import Foundation

public extension SightFormatter {
    /// A storage or network size in decimal units, as macOS shows file sizes: "640 KB", "2.1 MB",
    /// "61 MB".
    ///
    /// One decimal under 10, none from 10 up, and halves round up. A value that rounds to 1,000
    /// moves to the next unit ("1.0 MB", never "1000 KB"). Under 1 KB it counts bytes
    /// ("512 bytes"). A negative size gives the placeholder.
    func byteSize(_ bytes: Int64) -> String {
        size(bytes, base: 1000)
    }

    /// An amount of memory in binary units, as macOS shows memory: 24 GB is 25,769,803,776 bytes.
    ///
    /// The labels, decimals and rounding are those of `byteSize(_:)`; only the unit differs
    /// (1 KB is 1,024 bytes). A negative size gives the placeholder.
    func memorySize(_ bytes: Int64) -> String {
        size(bytes, base: 1024)
    }

    /// A transfer rate, the size of one second's worth followed by "/s": "4.2 MB/s", "310 KB/s".
    ///
    /// The rate is rounded to whole bytes first. A negative, non-finite or out-of-range rate
    /// gives the placeholder.
    func byteRate(bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0,
              let bytes = Int64(exactly: bytesPerSecond.rounded(.toNearestOrAwayFromZero))
        else { return Self.placeholder }
        return byteSize(bytes) + "/s"
    }
}

extension SightFormatter {
    /// Units from kilobytes up. Exabytes cover the largest Int64 in either base.
    private static let byteUnits = ["KB", "MB", "GB", "TB", "PB", "EB"]

    /// A size in units that are each `base` times the last, with at most three digits shown.
    private func size(_ bytes: Int64, base: Int128) -> String {
        guard bytes >= 0 else { return Self.placeholder }
        if bytes < 1000 {
            return bytes == 1 ? "1 byte" : "\(integer(bytes)) bytes"
        }
        // Int128 keeps `bytes * 10` exact for every Int64, and integer division keeps the
        // rounding exact where a Double would not (2,050,000 bytes is 2.1 MB, not 2.0 MB).
        let value = Int128(bytes)
        var divisor: Int128 = 1
        for (index, unit) in Self.byteUnits.enumerated() {
            divisor *= base
            let tenths = Self.roundedQuotient(value * 10, divisor)
            if tenths < 100 {
                return "\(oneDecimal(tenths: tenths)) \(unit)"
            }
            let whole = Self.roundedQuotient(value, divisor)
            if whole < 1000 || index == Self.byteUnits.count - 1 {
                return "\(integer(Int64(clamping: whole))) \(unit)"
            }
        }
        return Self.placeholder // Not reached: the last unit always returns.
    }

    /// `numerator / divisor` rounded to the nearest whole number, halves up. Both are non-negative.
    private static func roundedQuotient(_ numerator: Int128, _ divisor: Int128) -> Int128 {
        (numerator + divisor / 2) / divisor
    }

    /// A number of tenths written with one decimal in the locale's form ("2.1", "2,1").
    private func oneDecimal(tenths: Int128) -> String {
        let value = Decimal(sign: .plus, exponent: -1, significand: Decimal(Int64(clamping: tenths)))
        return value.formatted(Decimal.FormatStyle(locale: locale).precision(.fractionLength(1)))
    }
}
