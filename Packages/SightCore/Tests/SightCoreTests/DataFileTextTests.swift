// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// The rules for text that more than one kind of data file holds, which moved from the agent registry to SightCore in
/// M2-09. The registry's own tests read each rule through the registry's reader, with its lengths.
@Suite("Text in data files")
struct DataFileTextTests {
    // MARK: Text shown to people

    static let shown: [(String, String)] = [
        ("plain ASCII", "Example Service"),
        ("an accented letter", "Exämple"),
        ("an emoji", "Example \u{1F600}"),
        ("a combining mark after a letter", "Exa\u{0301}mple"),
        ("a CJK name", "\u{4F8B}\u{5B50}"),
        ("one character", "E"),
        ("a character from Unicode 15.0", "Example \u{1FAE8}"),
    ]

    @Test(arguments: shown)
    func `text a reader sees as written is allowed`(_ name: String, text: String) {
        #expect(DataFileText.isDisplayText(text, maximumBytes: 64), "\(name)")
    }

    static let hidden: [(String, String)] = [
        ("empty", ""),
        ("a space first", " Example"),
        ("a no-break space last", "Example\u{A0}"),
        ("a combining accent first", "\u{0301}Example"),
        ("a spacing mark first", "\u{0903}Example"),
        ("an enclosing mark first", "\u{20DD}Example"),
        ("a right-to-left override", "Example \u{202E}elpmaxE"),
        ("a direction isolate", "Example \u{2067}A"),
        ("a zero-width space", "Exam\u{200B}ple"),
        ("a line feed", "Example\nService"),
        ("a NUL", "Example\u{0}"),
        ("a line separator", "Example\u{2028}A"),
        ("a paragraph separator", "Example\u{2029}A"),
        ("a private-use character", "\u{F8FF} Example"),
        ("a byte order mark", "\u{FEFF}Example"),
        ("a Hangul filler", "\u{3164}"),
        ("a variation selector after a letter", "Example\u{FE0E}"),
        ("a combining grapheme joiner", "Exam\u{034F}ple"),
        ("a language tag", "Example\u{E0001}"),
        ("an unassigned scalar", "Example\u{0378}"),
        ("a noncharacter", "Example\u{FFFF}"),
        ("a noncharacter beyond the first plane", "Example\u{1FFFE}"),
        ("a character from Unicode 15.1", "Example \u{2FFC}"),
        ("a character from Unicode 16.0", "Example \u{1FAE9}"),
    ]

    @Test(arguments: hidden)
    func `text that may be drawn as nothing or as something else is refused`(_ name: String, text: String) {
        #expect(!DataFileText.isDisplayText(text, maximumBytes: 64), "\(name)")
    }

    @Test func `the newest Unicode version allowed is 15.0`() {
        #expect(DataFileText.newestUnicode.major == 15)
        #expect(DataFileText.newestUnicode.minor == 0)
    }

    @Test(arguments: [1, 64, 160])
    func `text shown to people is allowed up to its kind's length in bytes, and refused one byte past it`(
        _ maximum: Int
    ) {
        let atLimit = String(repeating: "a", count: maximum)
        // A two-byte letter last, so the limit counts bytes, not characters.
        let twoBytes = String(repeating: "a", count: maximum - 1) + "\u{E9}"

        #expect(DataFileText.isDisplayText(atLimit, maximumBytes: maximum))
        #expect(!DataFileText.isDisplayText(atLimit + "a", maximumBytes: maximum))
        #expect(!DataFileText.isDisplayText(twoBytes, maximumBytes: maximum))
    }

    @Test(arguments: [0, -1, Int.min])
    func `a length below one allows no text, and does not trap`(_ maximum: Int) {
        #expect(!DataFileText.isDisplayText("a", maximumBytes: maximum))
        #expect(!DataFileText.isKey("a", maximumBytes: maximum))
    }

    // MARK: Keys

    static let keys: [(String, Bool)] = [
        ("example-service", true),
        ("a", true),
        ("0", true),
        ("-", true),
        ("", false),
        ("Example", false),
        ("example_service", false),
        ("example service", false),
        ("example.service", false),
        ("ex\u{0430}mple", false),
        ("caf\u{E9}", false),
    ]

    @Test(arguments: keys)
    func `a key is lower-case letters, digits and hyphens`(_ text: String, allowed: Bool) {
        #expect(DataFileText.isKey(text, maximumBytes: 64) == allowed, "\(text.unicodeScalars.map(\.value))")
    }

    @Test func `a key is allowed up to its kind's length and refused one byte past it`() {
        #expect(DataFileText.isKey(String(repeating: "k", count: 64), maximumBytes: 64))
        #expect(!DataFileText.isKey(String(repeating: "k", count: 65), maximumBytes: 64))
        #expect(DataFileText.isKey(String(repeating: "k", count: 65), maximumBytes: 65))
    }

    // MARK: Whole numbers

    static let numbers: [(String, Int?)] = [
        ("0", 0),
        ("1", 1),
        ("007", 7),
        ("123456789012345678", 123_456_789_012_345_678),
        ("1234567890123456789", nil),
        ("", nil),
        ("-1", nil),
        ("+1", nil),
        ("1.0", nil),
        ("1e3", nil),
        (" 1", nil),
        ("\u{0661}", nil),
    ]

    @Test(arguments: numbers)
    func `a whole number is one to eighteen ASCII digits`(_ text: String, value: Int?) {
        #expect(DataFileText.wholeNumber(text) == value, "\(text)")
    }

    // MARK: The placeholder

    @Test func `the placeholder is found anywhere in text, byte for byte`() {
        #expect(DataFileText.hasPlaceholder("VERIFY"))
        #expect(DataFileText.hasPlaceholder("api.VERIFY.example"))
        #expect(DataFileText.hasPlaceholder("xVERIFYx"))
        #expect(!DataFileText.hasPlaceholder("VERIF"))
        #expect(!DataFileText.hasPlaceholder("verify"))
        #expect(!DataFileText.hasPlaceholder("VER IFY"))
        #expect(!DataFileText.hasPlaceholder(""))
        #expect(DataFileText.placeholder == Array("VERIFY".utf8))
    }

    @Test func `the placeholder is found in any key or string of a value, and not in a number`() {
        let inKey = DataFileNode.object([DataFileMember(key: "VERIFY", value: .number("1"))])
        let inString = DataFileNode.array([.null, .bool(true), .array([.string("x VERIFY")])])
        let none = DataFileNode.object([DataFileMember(key: "kind", value: .array([.string("verify"), .null]))])

        #expect(DataFileText.hasPlaceholder(in: inKey))
        #expect(DataFileText.hasPlaceholder(in: inString))
        #expect(!DataFileText.hasPlaceholder(in: none))
        #expect(!DataFileText.hasPlaceholder(in: .number("1")))
    }

    @Test func `the placeholder is looked for at the deepest nesting a data file may have, without recursion`() {
        var node = DataFileNode.string("VERIFY")
        for depth in 0 ..< DataFileLimits.maximumDepth {
            node = depth.isMultiple(of: 2) ? .array([node]) : .object([DataFileMember(key: "k", value: node)])
        }

        #expect(DataFileText.hasPlaceholder(in: node))
    }

    // MARK: One of a fixed list

    enum Colour: String, CaseIterable {
        case cafe = "caf\u{E9}"
        case plain
    }

    @Test func `a value of a fixed list is found byte for byte, not as Unicode text`() {
        let found: Colour? = DataFileText.oneOf("plain")
        let composed: Colour? = DataFileText.oneOf("caf\u{E9}")
        let decomposed: Colour? = DataFileText.oneOf("cafe\u{301}")
        let otherCase: Colour? = DataFileText.oneOf("Plain")

        #expect(found == .plain)
        #expect(composed == .cafe)
        #expect(decomposed == nil)
        #expect(otherCase == nil)
    }
}
