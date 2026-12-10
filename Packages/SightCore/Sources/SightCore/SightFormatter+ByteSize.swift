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

    /// The Mac's installed memory, as a whole number of binary gigabytes, as macOS shows it: "8 GB",
    /// "24 GB", never "8.0 GB" (copy guide §7). Halves round up. Under half a gigabyte, which no
    /// Mac has, it reads as `memorySize(_:)`. A negative size gives the placeholder.
    func installedMemory(_ bytes: Int64) -> String {
        installedMemoryQuantity(bytes)?.text ?? Self.placeholder
    }

    /// `installedMemory(_:)` with the number and the unit apart. `nil` where `installedMemory(_:)`
    /// gives the placeholder.
    func installedMemoryQuantity(_ bytes: Int64) -> Quantity? {
        guard bytes >= 0 else { return nil }
        let gigabyte: Int128 = 1_073_741_824
        let whole = Self.roundedQuotient(Int128(bytes), gigabyte)
        guard whole > 0 else { return memorySizeQuantity(bytes) }
        let number = integer(Int64(clamping: whole))
        let unit = Self.byteUnits[2]
        return Quantity(number: number, unit: unit.symbol, spokenText: "\(number) \(unit.words)")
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
        wholeBytes(bytesPerSecond).flatMap { size($0, base: 1000, per: .second) }
    }

    /// The compact form of a rate, for a vitals tile only (copy guide §7): exactly zero reads
    /// "0 KB/s", 1 to 999 bytes a second "<1 KB/s", and from 1 KB/s up as `byteRateQuantity`.
    /// VoiceOver still reads the exact rate. `nil` where `byteRate(bytesPerSecond:)` gives the
    /// placeholder.
    ///
    /// The rate is rounded to whole bytes first, as everywhere: 0.4 bytes a second is zero.
    func compactByteRateQuantity(bytesPerSecond: Double) -> Quantity? {
        guard let bytes = wholeBytes(bytesPerSecond), let exact = size(bytes, base: 1000, per: .second)
        else { return nil }
        guard bytes < 1000 else { return exact }
        let number = bytes == 0 ? integer(0) : "<" + integer(1)
        return Quantity(
            number: number,
            unit: Self.byteUnits[0].symbol + RatePeriod.second.symbol,
            spokenText: exact.spokenText
        )
    }
}

public extension SightFormatter {
    /// A number and its unit, apart, as a view sets them: "4.2" in one style and "MB/s" in a
    /// smaller one. `text` is what the formatter's single-string form gives.
    struct Quantity: Sendable, Hashable {
        /// The number in the locale's form: "4.2", "310"; "1,000" never appears (it moves up a
        /// unit). In the compact form of a rate it can be "<1".
        public let number: String

        /// The unit as it is printed: "MB/s", "KB", "bytes".
        public let unit: String

        /// The exact amount in words, for VoiceOver: "4.2 megabytes per second", "512 bytes per
        /// second". Units are US English, as the printed ones are.
        public let spokenText: String

        /// The number and the unit with a space between them, as the formatter prints them.
        public var text: String {
            "\(number) \(unit)"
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

    /// A rate rounded to whole bytes, or `nil` when it is negative, not finite or out of range.
    private func wholeBytes(_ bytesPerSecond: Double) -> Int64? {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return nil }
        return Int64(exactly: bytesPerSecond.rounded(.toNearestOrAwayFromZero))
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
            let number = integer(bytes)
            return Quantity(number: number, unit: unit + symbolSuffix, spokenText: "\(number) \(unit)\(wordsSuffix)")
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
                let number = oneDecimal(tenths: tenths)
                return Quantity(number: number, unit: symbol, spokenText: "\(number) \(words)")
            }
            let whole = Self.roundedQuotient(value, divisor)
            if whole < 1000 || index == Self.byteUnits.count - 1 {
                let number = integer(Int64(clamping: whole))
                return Quantity(number: number, unit: symbol, spokenText: "\(number) \(words)")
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
