// SPDX-License-Identifier: Apache-2.0

/// The byte rules host names and the public suffix list are read by. Every rule reads one byte; none builds a pattern,
/// and none compares with `String ==`, which treats canonically equivalent text as equal (the Kelvin sign equals the
/// letter `K`).
enum NameBytes {
    static let dot = UInt8(ascii: ".")
    static let hyphen = UInt8(ascii: "-")
    static let underscore = UInt8(ascii: "_")
    static let asterisk = UInt8(ascii: "*")
    static let exclamation = UInt8(ascii: "!")
    static let slash = UInt8(ascii: "/")
    static let space = UInt8(ascii: " ")
    static let tab = UInt8(ascii: "\t")
    static let lineFeed = UInt8(ascii: "\n")
    static let delete: UInt8 = 0x7F

    /// The first byte that is not ASCII.
    static let firstNonASCII: UInt8 = 0x80

    static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
    }

    static func isUpperLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
    }

    /// The byte with an ASCII upper-case letter made lower case, and any other byte as it is.
    static func folded(_ byte: UInt8) -> UInt8 {
        isUpperLetter(byte) ? byte | 0x20 : byte
    }

    /// Whether the byte is a space or a tab, the two bytes the suffix list's format reads as whitespace.
    static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == space || byte == tab
    }
}
