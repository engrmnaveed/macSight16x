// SPDX-License-Identifier: Apache-2.0

/// Sizes and durations in filter text: digits, at most three decimals after a dot, then a unit in any ASCII case
/// (`1.2MB`, `500ms`). The amount is a whole number of bytes or milliseconds; every step is checked for overflow.
enum FilterAmount {
    struct Unit {
        let symbol: String
        let factor: UInt64
    }

    /// Why an amount does not read.
    enum Problem: Error {
        /// Not digits, a dot and a unit, or not a whole number of the base unit.
        case badValue
        /// A duration with no unit.
        case missingUnit
        /// Past `UInt64.max` of the base unit.
        case outOfRange
    }

    /// Decimal size units, as macOS shows storage and network sizes, largest first. With no unit, an amount is bytes.
    static let sizeUnits = [
        Unit(symbol: "TB", factor: 1_000_000_000_000),
        Unit(symbol: "GB", factor: 1_000_000_000),
        Unit(symbol: "MB", factor: 1_000_000),
        Unit(symbol: "KB", factor: 1000),
        Unit(symbol: "B", factor: 1),
    ]

    /// Duration units in milliseconds, largest first. A duration needs one.
    static let durationUnits = [
        Unit(symbol: "d", factor: 86_400_000),
        Unit(symbol: "h", factor: 3_600_000),
        Unit(symbol: "min", factor: 60000),
        Unit(symbol: "s", factor: 1000),
        Unit(symbol: "ms", factor: 1),
    ]

    /// A size, in bytes.
    static func size(_ value: [Unicode.Scalar]) throws(Problem) -> UInt64 {
        try read(value, units: sizeUnits, unitRequired: false)
    }

    /// A duration, in milliseconds.
    static func duration(_ value: [Unicode.Scalar]) throws(Problem) -> UInt64 {
        try read(value, units: durationUnits, unitRequired: true)
    }

    private static func read(
        _ value: [Unicode.Scalar],
        units: [Unit],
        unitRequired: Bool
    ) throws(Problem) -> UInt64 {
        guard let (whole, fraction) = number(startOf: value[...]) else { throw .badValue }
        let symbol = value[fraction.endIndex...]
        let factor: UInt64
        if symbol.isEmpty {
            guard !unitRequired else { throw .missingUnit }
            factor = 1
        } else {
            guard let unit = Self.unit(named: symbol, in: units) else { throw .badValue }
            factor = unit.factor
        }
        return try amount(whole: whole, fraction: fraction, factor: factor)
    }

    /// The number an amount starts with: its digits, then those after a dot, one to three of them, or none and no dot.
    /// The second part ends where the number does. `nil` when the text starts with no number: `.5`, `1.`, `1.2345`.
    private static func number(
        startOf text: ArraySlice<Unicode.Scalar>
    ) -> (whole: ArraySlice<Unicode.Scalar>, fraction: ArraySlice<Unicode.Scalar>)? {
        let whole = text.prefix(while: FilterScalars.isASCIIDigit)
        guard !whole.isEmpty else { return nil }
        let rest = text[whole.endIndex...]
        guard rest.first == "." else { return (whole, rest.prefix(0)) }
        let fraction = rest.dropFirst().prefix(while: FilterScalars.isASCIIDigit)
        guard (1 ... 3).contains(fraction.count) else { return nil }
        return (whole, fraction)
    }

    /// The unit a word names, in any ASCII case, compared byte for byte. Only the unit's own ASCII symbol, never the
    /// word, is made lower case here.
    static func unit(named word: some Sequence<Unicode.Scalar>, in units: [Unit]) -> Unit? {
        FilterScalars.named(word, in: units) { $0.symbol.lowercased() }
    }

    /// Where a unit written apart from its number ends, or `nil`: when the value at `value` is a plain number for a
    /// size or duration key, and the next word after spaces is one of that key's units (`sent:>1 MB`). Reads at most
    /// the spaces and the one word after the value. Dots and digits that are no number (`...`, `1.2345`) are left to
    /// `size` and `duration`, which refuse them with a unit or without.
    static func unitApart(in scalars: [Unicode.Scalar], key: FilterKey, value: Range<Int>) -> Int? {
        let units: [Unit]
        switch key {
        case .sent, .received, .bytes, .length: units = sizeUnits
        case .duration: units = durationUnits
        default: return nil
        }
        guard number(startOf: scalars[value])?.fraction.endIndex == value.upperBound else { return nil }
        var start = value.upperBound
        while start < scalars.count, FilterScalars.isSeparator(scalars[start]) {
            start += 1
        }
        guard start > value.upperBound else { return nil }
        var end = start
        while end < scalars.count, FilterScalars.isBare(scalars[end]) {
            end += 1
        }
        return unit(named: scalars[start ..< end], in: units) == nil ? nil : end
    }

    /// The whole part times the unit, plus the fraction times the unit, which must come to a whole number.
    private static func amount(
        whole: ArraySlice<Unicode.Scalar>,
        fraction: ArraySlice<Unicode.Scalar>,
        factor: UInt64
    ) throws(Problem) -> UInt64 {
        var total: UInt64 = 0
        for digit in whole {
            total = try checked(total.multipliedReportingOverflow(by: 10))
            total = try checked(total.addingReportingOverflow(UInt64(digit.value - 0x30)))
        }
        total = try checked(total.multipliedReportingOverflow(by: factor))
        guard !fraction.isEmpty else { return total }
        // At most three digits, so the numerator is under 1,000 and the factor is at most 10^12: no overflow.
        var numerator: UInt64 = 0
        var denominator: UInt64 = 1
        for digit in fraction {
            numerator = numerator * 10 + UInt64(digit.value - 0x30)
            denominator *= 10
        }
        let scaled = numerator * factor
        guard scaled % denominator == 0 else { throw .badValue }
        return try checked(total.addingReportingOverflow(scaled / denominator))
    }

    private static func checked(_ result: (partialValue: UInt64, overflow: Bool)) throws(Problem) -> UInt64 {
        guard !result.overflow else { throw .outOfRange }
        return result.partialValue
    }

    /// A size in its shortest exact form, bytes with no unit: `1KB`, `1500`, `1.2GB`, `100KB`.
    static func sizeText(_ bytes: UInt64) -> String {
        let units = sizeUnits.dropLast()
        return shortest(bytes, units: Array(units) + [Unit(symbol: "", factor: 1)])
    }

    /// A duration in its shortest exact form, and zero as `0s`: `500ms`, `60s`, `1.5s`, `1.5h`.
    static func durationText(_ milliseconds: UInt64) -> String {
        milliseconds == 0 ? "0s" : shortest(milliseconds, units: durationUnits)
    }

    /// The shortest of the forms `amount` has in each unit with at most three decimals. Of forms equally short, one
    /// with no decimals, then the larger unit: `100KB`, not `0.1MB`.
    private static func shortest(_ amount: UInt64, units: [Unit]) -> String {
        var best: String?
        for unit in units {
            guard let written = written(amount, in: unit) else { continue }
            if let best, rank(best) <= rank(written) {
                continue
            }
            best = written
        }
        // The last unit is the base unit, in which every amount is written.
        return best ?? String(amount)
    }

    /// Shorter first, then no decimals first.
    private static func rank(_ written: String) -> (length: Int, decimals: Int) {
        (written.utf8.count, written.contains(".") ? 1 : 0)
    }

    /// The amount in one unit with at most three decimals, or `nil` if it needs more.
    private static func written(_ amount: UInt64, in unit: Unit) -> String? {
        guard unit.factor > 1 else { return String(amount) + unit.symbol }
        // Every unit above the base is a multiple of 1,000 of it, so a thousandth of a unit is whole.
        let thousandth = unit.factor / 1000
        let whole = amount / unit.factor
        let remainder = amount % unit.factor
        guard remainder % thousandth == 0 else { return nil }
        var decimals = String(remainder / thousandth)
        guard remainder > 0 else { return String(whole) + unit.symbol }
        decimals = String(repeating: "0", count: 3 - decimals.count) + decimals
        while decimals.hasSuffix("0") {
            decimals.removeLast()
        }
        return String(whole) + "." + decimals + unit.symbol
    }
}
