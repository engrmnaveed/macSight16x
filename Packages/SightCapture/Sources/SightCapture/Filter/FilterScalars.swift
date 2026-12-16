// SPDX-License-Identifier: Apache-2.0

/// The classes of scalar the filter language reads by (filter-language.md §2). The parser and the printer ask the same
/// functions, so what one refuses raw the other always escapes.
enum FilterScalars {
    /// The blank Braille pattern: not white space and not default-ignorable, but it draws nothing.
    static let blankBraille: UInt32 = 0x2800

    /// Space, tab, line feed and carriage return: what separates tokens outside quotes.
    static func isSeparator(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case " ", "\t", "\n", "\r": true
        default: false
        }
    }

    /// The characters that are syntax, or that are kept for it, outside quotes: `( ) " \ < > = ! & | ,`.
    static func isReserved(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "(", ")", "\"", "\\", "<", ">", "=", "!", "&", "|", ",": true
        default: false
        }
    }

    /// Whether a scalar cannot be seen, or changes how the text around it is shown: control and format characters
    /// (direction marks, overrides and isolates among them), line and paragraph separators, every white space other
    /// than the space, every default-ignorable code point (zero-width characters, joiners, variation selectors, tag
    /// characters, fillers), unassigned code points and noncharacters, and the blank Braille pattern. Such a scalar
    /// is never raw in a filter: it is written `\u{…}` inside quotes. The answer comes from the running system's
    /// Unicode tables, the same in the parser and in "Copy as filter".
    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .control, .format, .unassigned, .surrogate, .lineSeparator, .paragraphSeparator:
            return true
        default:
            break
        }
        if properties.isWhitespace, scalar != " " {
            return true
        }
        return properties.isDefaultIgnorableCodePoint || properties.isBidiControl || scalar.value == blankBraille
    }

    /// Whether a scalar may stand in a word outside quotes: not a separator, not reserved, not hidden.
    static func isBare(_ scalar: Unicode.Scalar) -> Bool {
        !isSeparator(scalar) && !isReserved(scalar) && !isHidden(scalar)
    }

    static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0" ... "9").contains(scalar)
    }

    /// The scalar with an ASCII capital made lower case, and any other scalar as it is.
    static func asciiLowercased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        ("A" ... "Z").contains(scalar) ? Unicode.Scalar(UInt8(scalar.value) | 0x20) : scalar
    }

    /// The text with its ASCII capitals made lower case and nothing else changed.
    static func asciiLowercased(_ scalars: some Sequence<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(scalars.map(asciiLowercased)))
    }

    /// The value of an ASCII hex digit, in either case.
    static func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar {
        case "0" ... "9": scalar.value - 0x30
        case "a" ... "f": scalar.value - 0x61 + 10
        case "A" ... "F": scalar.value - 0x41 + 10
        default: nil
        }
    }
}
