// SPDX-License-Identifier: Apache-2.0

/// The rules for kinds of text that more than one kind of data file holds: the placeholder, keys, names shown to
/// people, and whole numbers. Every rule reads bytes or scalars; none builds a pattern. Each kind of file passes in
/// its own lengths.
public enum DataFileText {
    /// The placeholder for a value not yet read from a real source.
    public static let placeholder = Array("VERIFY".utf8)

    /// Whether the text contains the placeholder, byte for byte.
    public static func hasPlaceholder(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count >= placeholder.count else { return false }
        for start in 0 ... bytes.count - placeholder.count
            where bytes[start ..< start + placeholder.count].elementsEqual(placeholder)
        {
            return true
        }
        return false
    }

    /// Whether the placeholder appears in any key or string of a value, looked for without recursion.
    public static func hasPlaceholder(in root: DataFileNode) -> Bool {
        var waiting = [root]
        while let node = waiting.popLast() {
            switch node {
            case let .object(members):
                for member in members {
                    if hasPlaceholder(member.key) {
                        return true
                    }
                    waiting.append(member.value)
                }
            case let .array(elements):
                waiting.append(contentsOf: elements)
            case let .string(text):
                if hasPlaceholder(text) {
                    return true
                }
            case .number, .bool, .null:
                break
            }
        }
        return false
    }

    /// A key: 1 to `maximumBytes` bytes of `a` to `z`, `0` to `9` and `-`.
    public static func isKey(_ text: String, maximumBytes: Int) -> Bool {
        isLength(text, maximumBytes: maximumBytes)
            && text.utf8.allSatisfy { isLowerLetter($0) || isDigit($0) || $0 == hyphen }
    }

    /// Text shown to people, such as a name: 1 to `maximumBytes` UTF-8 bytes that a reader sees as written. Refused
    /// are a space at either end, a combining mark at the start (it would attach to whatever is drawn before the
    /// text) and any character that may be drawn as nothing or as something else:
    ///
    /// - control, format (direction marks and overrides, joiners), line and paragraph separator and private-use
    ///   characters (a font may draw one as anything, such as a company's logo), and noncharacters;
    /// - default-ignorable characters: the ones Unicode says a renderer may leave out, such as the Hangul fillers,
    ///   the variation selectors and the combining grapheme joiner. Some are letters or marks, not format
    ///   characters, so the category alone does not catch them;
    /// - any character newer than `newestUnicode`, or not assigned at all: one with no Unicode age.
    ///
    /// That is a list of kinds of character, not a promise that no text is drawn blank: a few assigned characters
    /// draw as blank (the Braille blank, U+2800) and are not on it. A reviewer reads every name.
    public static func isDisplayText(_ text: String, maximumBytes: Int) -> Bool {
        guard isLength(text, maximumBytes: maximumBytes),
              let first = text.unicodeScalars.first, let last = text.unicodeScalars.last,
              !first.properties.isWhitespace, !last.properties.isWhitespace, !isMark(first)
        else { return false }
        return text.unicodeScalars.allSatisfy(isShown)
    }

    /// Whether a scalar is a combining mark: nonspacing, spacing or enclosing.
    private static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// The newest Unicode version a character in text shown to people may come from.
    ///
    /// Whether a character is assigned depends on the Unicode tables of the system that reads the file: a character
    /// newer than those tables has no age there. Refusing every character newer than one fixed version, no later than
    /// the tables of the oldest macOS Sight runs on, makes a name mean the same on every supported system. macOS 26's
    /// tables are at least 15.0 (**Verify** on the test Mac, actors-and-agents §3).
    public static let newestUnicode: Unicode.Version = (major: 15, minor: 0)

    /// Whether a scalar may be part of text shown to people: none of the kinds `isDisplayText` lists.
    ///
    /// An ASCII scalar is answered without looking up its properties, which is most of the cost of reading a file's
    /// names: every ASCII scalar is from Unicode 1.1 and is neither default-ignorable nor a noncharacter, the printable
    /// ones (U+0020 to U+007E) are of shown categories, and the others are controls. A test holds the two answers equal
    /// for every ASCII scalar.
    private static func isShown(_ scalar: Unicode.Scalar) -> Bool {
        guard scalar.isASCII else { return isShownByProperties(scalar) }
        return (0x20 ... 0x7E).contains(scalar.value)
    }

    /// Whether a scalar may be part of text shown to people, from its Unicode properties. A noncharacter has an age
    /// (U+FFFF is from Unicode 1.1), so only its own test refuses it.
    static func isShownByProperties(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        guard let age = properties.age, (age.major, age.minor) <= (newestUnicode.major, newestUnicode.minor),
              !properties.isDefaultIgnorableCodePoint, !properties.isNoncharacterCodePoint
        else { return false }
        switch properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate: return false
        default: return true
        }
    }

    /// A whole number of at least 0 written with digits only, or `nil`. Eighteen digits at most, so it fits.
    public static func wholeNumber(_ text: String) -> Int? {
        guard (1 ... 18).contains(text.utf8.count) else { return nil }
        var value = 0
        for byte in text.utf8 {
            guard isDigit(byte) else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }

    /// The case of a fixed list whose raw value is this text, byte for byte, or `nil`.
    public static func oneOf<Value: CaseIterable & RawRepresentable>(_ text: String) -> Value?
        where Value.RawValue == String
    {
        Value.allCases.first { $0.rawValue.utf8.elementsEqual(text.utf8) }
    }

    // MARK: Bytes

    /// Whether the text has 1 to `maximumBytes` UTF-8 bytes. A maximum below 1 allows none.
    private static func isLength(_ text: String, maximumBytes: Int) -> Bool {
        let count = text.utf8.count
        return count >= 1 && count <= maximumBytes
    }

    private static let hyphen = UInt8(ascii: "-")

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    private static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
    }
}
