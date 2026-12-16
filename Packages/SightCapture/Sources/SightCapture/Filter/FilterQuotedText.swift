// SPDX-License-Identifier: Apache-2.0

/// The escapes inside quoted filter text, and where quoted text ends (filter-language.md §2). Each function reads the
/// scalars it is given from one position, a bounded number of scalars, and changes nothing.
enum FilterQuotedText {
    /// The escape at `position`, a backslash inside quotes opened at `open`, and where the text after it starts.
    static func escape(
        in scalars: [Unicode.Scalar],
        at position: Int,
        open: Int
    ) throws(FilterError) -> (Unicode.Scalar, Int) {
        guard position + 1 < scalars.count else { throw FilterError(.unclosedQuote, open ..< open + 1) }
        switch scalars[position + 1] {
        case "\"", "\\":
            return (scalars[position + 1], position + 2)
        case "u":
            return try scalarEscape(in: scalars, at: position)
        default:
            throw FilterError(.unknownEscape, position ..< position + 2)
        }
    }

    /// `\u{` one to six hex digits `}`, naming a Unicode scalar value: not a surrogate, at most U+10FFFF. The error
    /// covers the escape as far as it was read.
    static func scalarEscape(
        in scalars: [Unicode.Scalar],
        at backslash: Int
    ) throws(FilterError) -> (Unicode.Scalar, Int) {
        var position = backslash + 2
        guard position < scalars.count, scalars[position] == "{" else {
            throw FilterError(.badScalarEscape, backslash ..< min(position + 1, scalars.count))
        }
        position += 1
        var value: UInt32 = 0
        var digits = 0
        while position < scalars.count {
            let scalar = scalars[position]
            if scalar == "}" {
                guard digits > 0, let read = Unicode.Scalar(value) else { break }
                return (read, position + 1)
            }
            guard digits < 6, let digit = FilterScalars.hexValue(scalar) else { break }
            value = value << 4 | digit
            digits += 1
            position += 1
        }
        throw FilterError(.badScalarEscape, backslash ..< min(position + 1, scalars.count))
    }

    /// Where quoted text starting at `open` ends: past its closing quote, or at the end of the text. A backslash
    /// passes over the character after it; nothing else is checked. For the position of a fault met at its start.
    static func extent(in scalars: [Unicode.Scalar], from open: Int) -> Int {
        var position = open + 1
        while position < scalars.count {
            switch scalars[position] {
            case "\\": position += 2
            case "\"": return position + 1
            default: position += 1
            }
        }
        return scalars.count
    }
}
