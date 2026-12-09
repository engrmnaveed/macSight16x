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
        byteSizeQuantity(bytes)?.text ?? Self.placeholder
    }

    /// An amount of memory in binary units, as macOS shows memory: 24 GB is 25,769,803,776 bytes.
    ///
    /// The labels, decimals and rounding are those of `byteSize(_:)`; only the unit differs
    /// (1 KB is 1,024 bytes). A negative size gives the placeholder.
    func memorySize(_ bytes: Int64) -> String {
        memorySizeQuantity(bytes)?.text ?? Self.placeholder
    }

    /// A transfer rate, the size of one second's worth followed by "/s": "4.2 MB/s", "310 KB/s".
    ///
    /// The rate is rounded to whole bytes first. A negative, non-finite or out-of-range rate
    /// gives the placeholder.
    func byteRate(bytesPerSecond: Double) -> String {
        byteRateQuantity(bytesPerSecond: bytesPerSecond)?.text ?? Self.placeholder
    }

    /// `byteSize(_:)` with the number and the unit apart, for a view that sets them in different
    /// styles. `nil` where `byteSize(_:)` gives the placeholder.
    func byteSizeQuantity(_ bytes: Int64) -> Quantity? {
        size(bytes, base: 1000, per: nil)
    }

    /// `memorySize(_:)` with the number and the unit apart. `nil` where `memorySize(_:)` gives the
    /// placeholder.
    func memorySizeQuantity(_ bytes: Int64) -> Quantity? {
        size(bytes, base: 1024, per: nil)
    }

    /// `byteRate(bytesPerSecond:)` with the number and the unit apart: "4.2" and "MB/s". `nil`
    /// where `byteRate(bytesPerSecond:)` gives the placeholder.
    func byteRateQuantity(bytesPerSecond: Double) -> Quantity? {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0,
              let bytes = Int64(exactly: bytesPerSecond.rounded(.toNearestOrAwayFromZero))
        else { return nil }
        return size(bytes, base: 1000, per: .second)
    }
}

public extension SightFormatter {
    /// A number and its unit, apart, as a view sets them: "4.2" in one style and "MB/s" in a
    /// smaller one. `text` is what the formatter's single-string form gives.
    struct Quantity: Sendable, Hashable {
        /// The number in the locale's form: "4.2", "310", "1,000" never appears (it moves up a unit).
        public let number: String

        /// The unit as it is printed: "MB/s", "KB", "bytes".
        public let unit: String

        /// The unit in words, for VoiceOver: "megabytes per second", "kilobytes", "bytes". US
        /// English, as the printed units are.
        public let spokenUnit: String

        /// The number and the unit with a space between them, as the formatter prints them.
        public var text: String {
            "\(number) \(unit)"
        }

        /// The number and the unit in words, for VoiceOver: "4.2 megabytes per second".
        public var spokenText: String {
            "\(number) \(spokenUnit)"
        }
    }
}

extension SightFormatter {
    /// The time a rate is counted over.
    enum RatePeriod {
        case second

        var symbol: String {
            "/s"
        }

        var words: String {
            " per second"
        }
    }

    /// Units from kilobytes up, as printed and in words. Exabytes cover the largest Int64 in
    /// either base.
    private static let byteUnits: [(symbol: String, words: String)] = [
        ("KB", "kilobytes"),
        ("MB", "megabytes"),
        ("GB", "gigabytes"),
        ("TB", "terabytes"),
        ("PB", "petabytes"),
        ("EB", "exabytes"),
    ]

    /// A size in units that are each `base` times the last, with at most three digits shown.
    private func size(_ bytes: Int64, base: Int128, per period: RatePeriod?) -> Quantity? {
        guard bytes >= 0 else { return nil }
        let symbolSuffix = period?.symbol ?? ""
        let wordsSuffix = period?.words ?? ""
        if bytes < 1000 {
            let unit = bytes == 1 ? "byte" : "bytes"
            return Quantity(number: integer(bytes), unit: unit + symbolSuffix, spokenUnit: unit + wordsSuffix)
        }
        // Int128 keeps `bytes * 10` exact for every Int64, and integer division keeps the
        // rounding exact where a Double would not (2,050,000 bytes is 2.1 MB, not 2.0 MB).
        let value = Int128(bytes)
        var divisor: Int128 = 1
        for (index, unit) in Self.byteUnits.enumerated() {
            divisor *= base
            let symbol = unit.symbol + symbolSuffix
            let words = unit.words + wordsSuffix
            let tenths = Self.roundedQuotient(value * 10, divisor)
            if tenths < 100 {
                return Quantity(number: oneDecimal(tenths: tenths), unit: symbol, spokenUnit: words)
            }
            let whole = Self.roundedQuotient(value, divisor)
            if whole < 1000 || index == Self.byteUnits.count - 1 {
                return Quantity(number: integer(Int64(clamping: whole)), unit: symbol, spokenUnit: words)
            }
        }
        return nil // Not reached: the last unit always returns.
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
