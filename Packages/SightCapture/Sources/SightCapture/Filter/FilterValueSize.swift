// SPDX-License-Identifier: Apache-2.0

/// The bytes and stars of one value read so far, refused as soon as either passes its limit.
struct FilterValueSize {
    /// Where the value starts, its opening quote when it has one.
    let start: Int
    private var bytes = 0
    private var stars = 0

    init(start: Int) {
        self.start = start
    }

    /// Counts one scalar of a bare value, at `position`.
    mutating func add(_ scalar: Unicode.Scalar, at position: Int) throws(FilterError) {
        bytes += UTF8.width(scalar)
        guard bytes <= FilterLimits.valueBytes else { throw FilterError(.valueTooLong, start ..< position + 1) }
        if scalar == "*" {
            stars += 1
            guard stars <= FilterLimits.stars else { throw FilterError(.tooManyStars, position ..< position + 1) }
        }
    }

    /// Counts one scalar of a quoted value, read from text that ends before `end`. A star in quotes is a star.
    mutating func addQuoted(_ scalar: Unicode.Scalar, endingBefore end: Int) throws(FilterError) {
        bytes += UTF8.width(scalar)
        guard bytes <= FilterLimits.valueBytes else { throw FilterError(.valueTooLong, start ..< end) }
    }
}
