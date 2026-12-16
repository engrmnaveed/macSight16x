// SPDX-License-Identifier: Apache-2.0

/// The classes of scalar the filter language reads by (filter-language.md §2). The parser and the printer ask the same
/// functions, so what one refuses raw the other always escapes.
enum FilterScalars {
    /// Scalars that are not white space, not default-ignorable and not format characters, but that draw nothing or
    /// nothing of their own: U+2800, the blank Braille pattern; U+1D159, the musical null notehead, which draws
    /// nothing; U+16FE4, the Khitan small script filler, a filler as the Hangul fillers are; U+FFFC, the object
    /// replacement character, which stands for an embedded object and is drawn as one or not at all.
    static let drawsNothing: Set<UInt32> = [0x2800, 0x1D159, 0x16FE4, 0xFFFC]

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
    /// characters, fillers), unassigned code points and noncharacters, and the four in `drawsNothing`. Such a scalar is
    /// never raw in a filter: it is written `\u{…}` inside quotes. The answer comes from the running system's Unicode
    /// tables, the same in the parser and in "Copy as filter".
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
        return properties.isDefaultIgnorableCodePoint || properties.isBidiControl || drawsNothing.contains(scalar.value)
    }

    /// Whether a scalar is a combining mark (general category Mn, Mc or Me), which draws on the character before it.
    /// Raw, it must follow a raw character of its own value: at the start of a value, or after a star or an escape,
    /// it would draw on the space, colon, quote, star or escape instead, and is written `\u{…}`.
    static func isCombiningMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// The code points Unicode gives to right-to-left scripts: the ranges whose characters default to the bidirectional
    /// classes R and AL in the Unicode Character Database (DerivedBidiClass.txt), merged. Swift has no bidirectional
    /// class of a scalar, so the printer reads it from these.
    static let rightToLeftRanges: [ClosedRange<UInt32>] = [
        0x0590 ... 0x08FF, 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFF, 0x10800 ... 0x10FFF, 0x1E800 ... 0x1EFFF,
    ]

    /// Whether a scalar is written right to left: in `rightToLeftRanges` and not a combining mark. Generous on purpose:
    /// it counts the digits and signs of those scripts too, since it only decides whether to write `and`.
    static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool {
        rightToLeftRanges.contains { $0.contains(scalar.value) } && !isCombiningMark(scalar)
    }

    /// Whether a scalar sets a direction around it: a letter, or a right-to-left scalar. Spaces, punctuation, quotes,
    /// digits, symbols and marks take their direction from the scalars around them.
    static func setsDirection(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: isRightToLeft(scalar)
        }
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

    /// The text's bytes with ASCII capitals made lower case, or `nil` if any scalar is not ASCII. Words read from
    /// filter text are compared this way, byte for byte, never with `String` equality, under which the Kelvin sign
    /// is `K` and U+037E is `;`.
    static func asciiFoldedBytes(_ scalars: some Sequence<Unicode.Scalar>) -> [UInt8]? {
        var bytes: [UInt8] = []
        for scalar in scalars {
            guard scalar.isASCII else { return nil }
            bytes.append(UInt8(asciiLowercased(scalar).value))
        }
        return bytes
    }

    /// The first of `candidates` whose name, in bytes, is the text with its ASCII capitals folded, or `nil`.
    static func named<Candidate>(
        _ scalars: some Sequence<Unicode.Scalar>,
        in candidates: [Candidate],
        name: (Candidate) -> String
    ) -> Candidate? {
        guard let bytes = asciiFoldedBytes(scalars) else { return nil }
        return candidates.first { name($0).utf8.elementsEqual(bytes) }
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
