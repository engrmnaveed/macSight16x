// SPDX-License-Identifier: Apache-2.0

/// The unit an interface's packet timestamps count in: a negative power of ten or of two of a second.
///
/// It is the one byte of the interface's `if_tsresol` option. When the high bit is clear the low seven bits are N and
/// the unit is 10^-N seconds; when it is set the unit is 2^-N seconds. Every byte is a valid resolution, so reading
/// one never fails. An interface that does not state one counts in microseconds.
public struct PcapngTimestampResolution: RawRepresentable, Sendable, Hashable, Codable {
    /// The option's byte.
    public let rawValue: UInt8

    /// Wraps the option's byte.
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Millionths of a second, the resolution of an interface that states none.
    public static let microseconds = PcapngTimestampResolution(rawValue: 6)

    /// Billionths of a second.
    public static let nanoseconds = PcapngTimestampResolution(rawValue: 9)

    /// A unit of 10^-exponent seconds, for an exponent of 0 to 127.
    public static func decimal(exponent: UInt8) -> PcapngTimestampResolution? {
        exponent < 0x80 ? PcapngTimestampResolution(rawValue: exponent) : nil
    }

    /// A unit of 2^-exponent seconds, for an exponent of 0 to 127.
    public static func binary(exponent: UInt8) -> PcapngTimestampResolution? {
        exponent < 0x80 ? PcapngTimestampResolution(rawValue: 0x80 | exponent) : nil
    }

    /// Whether the unit is a power of two rather than of ten.
    public var isBinary: Bool {
        rawValue & 0x80 != 0
    }

    /// N in 10^-N or 2^-N seconds.
    public var exponent: UInt8 {
        rawValue & 0x7F
    }

    /// How long `units` of this resolution last, cut to whole attoseconds. It never traps, whatever the count.
    public func duration(of units: UInt64) -> Duration {
        let count = UInt128(units)
        let attoseconds: UInt128
        if isBinary {
            // Below 2^64 times 10^18, which is below 2^124, so the product fits.
            attoseconds = (count * Self.attosecondsPerSecond) >> UInt128(exponent)
        } else if exponent <= 18 {
            attoseconds = count * Self.powerOfTen(18 - Int(exponent))
        } else {
            // A count below 2^64 is below 10^20: dividing by 10^20 or more leaves nothing.
            let divisor = Int(exponent) - 18
            attoseconds = divisor < 20 ? count / Self.powerOfTen(divisor) : 0
        }
        return Duration(attoseconds: Int128(attoseconds))
    }

    /// The number of whole units in `duration`, rounded down, or nil if it is negative or too many to count in 64 bits.
    public func units(of duration: Duration) -> UInt64? {
        guard duration.attoseconds >= 0 else { return nil }
        let attoseconds = UInt128(duration.attoseconds)
        let units: UInt128
        if isBinary {
            let wide = attoseconds.multipliedFullWidth(by: UInt128(1) << UInt128(exponent))
            // The quotient fits in 128 bits only when the high half is below the divisor.
            guard wide.high < Self.attosecondsPerSecond else { return nil }
            units = Self.attosecondsPerSecond.dividingFullWidth(wide).quotient
        } else if exponent <= 18 {
            units = attoseconds / Self.powerOfTen(18 - Int(exponent))
        } else {
            let multiplier = Int(exponent) - 18
            guard multiplier <= 38 else { return attoseconds == 0 ? 0 : nil }
            let product = attoseconds.multipliedReportingOverflow(by: Self.powerOfTen(multiplier))
            guard !product.overflow else { return nil }
            units = product.partialValue
        }
        return units <= UInt128(UInt64.max) ? UInt64(units) : nil
    }

    private static let attosecondsPerSecond: UInt128 = 1_000_000_000_000_000_000

    /// 10 to the power `exponent`, for an exponent of 0 to 38, the largest that fits in 128 bits.
    private static func powerOfTen(_ exponent: Int) -> UInt128 {
        var value: UInt128 = 1
        for _ in 0 ..< min(exponent, 38) {
            value *= 10
        }
        return value
    }
}
