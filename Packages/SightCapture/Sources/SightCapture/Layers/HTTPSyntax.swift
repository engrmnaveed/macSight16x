// SPDX-License-Identifier: Apache-2.0

/// The characters HTTP gives a meaning.
enum HTTPSyntax {
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let colon = UInt8(ascii: ":")
    static let lineFeed = UInt8(ascii: "\n")
    static let carriageReturn = UInt8(ascii: "\r")

    /// A line whose end is here.
    struct Line {
        /// The index just past its text.
        var textEnd: Int
        /// The index just past the characters that end it: a line feed, and a carriage return before it if there is
        /// one (RFC 9112 §2.2).
        var end: Int

        /// The first line of `bytes`, or `nil` when its end is not in them.
        init?(_ bytes: ArraySlice<UInt8>) {
            guard let lineFeed = bytes.firstIndex(of: HTTPSyntax.lineFeed) else { return nil }
            end = lineFeed + 1
            textEnd = bytes[..<lineFeed].last == HTTPSyntax.carriageReturn ? lineFeed - 1 : lineFeed
        }
    }

    static func isDigit(_ byte: UInt8) -> Bool {
        (0x30 ... 0x39).contains(byte)
    }

    /// The characters of a method and of a header's name (RFC 9110 §5.6.2).
    static func isTokenCharacter(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x30 ... 0x39, 0x41 ... 0x5A, 0x61 ... 0x7A: true
        case UInt8(ascii: "!"), 0x23 ... 0x27, UInt8(ascii: "*"), UInt8(ascii: "+"), UInt8(ascii: "-"),
             UInt8(ascii: "."), 0x5E ... 0x60, UInt8(ascii: "|"), UInt8(ascii: "~"): true
        default: false
        }
    }

    static func isWhiteSpace(_ byte: UInt8) -> Bool {
        byte == space || byte == tab
    }

    /// Whether a character is one of the two that end a line.
    static func endsLine(_ byte: UInt8) -> Bool {
        byte == lineFeed || byte == carriageReturn
    }

    /// Whether a line's text has none of the characters a value may never have (RFC 9110 §5.5). Of the control
    /// characters that is the carriage return and the zero; a reader may keep the others.
    static func isText(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.allSatisfy { $0 != carriageReturn && $0 != 0 }
    }

    /// A line's text without the white space at its end.
    static func trimmed(_ text: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        text[..<(text.lastIndex { !isWhiteSpace($0) }.map { $0 + 1 } ?? text.startIndex)]
    }

    /// Whether a header's name is this one, which is given in small letters. The case of its letters says nothing
    /// (RFC 9112 §5).
    static func isName(_ name: ArraySlice<UInt8>, _ known: String) -> Bool {
        name.elementsEqual(known.utf8) { ((0x41 ... 0x5A).contains($0) ? $0 | 0x20 : $0) == $1 }
    }
}
