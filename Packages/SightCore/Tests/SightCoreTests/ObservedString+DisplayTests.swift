// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// Observed text as it is shown: no control, direction or other invisible characters, never empty or blank (from the
/// reviews of M1-08 and M1-11).
struct ObservedStringDisplayTests {
    @Test(arguments: ["Macintosh HD", "Studio-5G", "Données", "a  b", " padded ", "e\u{301}", "数据"])
    func `other text is shown unchanged`(name: String) {
        #expect(ObservedString(name).displayText == name)
    }

    @Test func `a direction override cannot make a name read as something else`() {
        // "invoice" + right-to-left override + "fdp.exe" would show as "invoiceexe.pdf".
        #expect(ObservedString("invoice\u{202E}fdp.exe").displayText == "invoicefdp.exe")
    }

    @Test(arguments: [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069])
    func `each direction control is taken out`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(ObservedString("a\(Character(scalar))b").displayText == "ab")
    }

    @Test(arguments: [0x00, 0x07, 0x1B, 0x1F, 0x7F, 0x80, 0x9F])
    func `each other control character is taken out`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(ObservedString("a\(Character(scalar))b").displayText == "ab")
    }

    @Test(arguments: [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029])
    func `each line break and tab becomes a space`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(ObservedString("a\(Character(scalar))b").displayText == "a b")
    }

    @Test func `escape sequences lose their escape, and a carriage return and line feed give two spaces`() {
        #expect(ObservedString("disk\u{1B}[31m").displayText == "disk[31m")
        #expect(ObservedString("two\r\nlines").displayText == "two  lines")
    }

    @Test func `only the first four marks on each letter are shown`() {
        let four = "\u{300}\u{301}\u{20DD}\u{323}"
        let name = "a\(four)\u{200B}\u{304}b\(four)" + String(repeating: "\u{331}", count: 1000)
        let observed = ObservedString(name)
        let shown = "a\(four)b\(four)"
        #expect(observed.displayText == shown)
        #expect(observed.untrusted.utf8.elementsEqual(name.utf8))
        #expect(observed != ObservedString(shown))
    }

    @Test func `joiners and spacing marks do not start another letter`() {
        let full = "က\u{103D}\u{200D}\u{103E}\u{903}\u{102D}\u{102F}"
        #expect(ObservedString(full + "\u{200C}\u{20DE}").displayText == full)
        let burmese = "လျှို့ဝှက်\u{300}\u{301}\u{302}"
        #expect(ObservedString(burmese + "\u{303}").displayText == burmese)
    }

    @Test(arguments: [0x6E5, 0x6E6] + Array(0xFC5E ... 0xFC63) + Array(0xFE70 ... 0xFE7F))
    func `an Arabic sign encoded as a letter counts toward the four marks`(_ value: Int) throws {
        let sign = try String(#require(Unicode.Scalar(value)))
        let stack = String(repeating: sign, count: 30)
        #expect(ObservedString("a" + stack).displayText == "a" + String(repeating: sign, count: 4))
        #expect(ObservedString("a\u{301}" + stack).displayText == "a\u{301}" + String(repeating: sign, count: 3))
    }

    @Test func `a diaeresis or a selector between marks starts no new letter`() {
        let group = "\u{A8}" + String(repeating: "\u{301}", count: 4)
        let name = "a" + String(repeating: group, count: 12)
        #expect(ObservedString(name).displayText == "a" + group + String(repeating: "\u{A8}", count: 11))
        let pair = "\u{301}\u{FE00}"
        let varied = "a" + String(repeating: pair, count: 40)
        #expect(ObservedString(varied).displayText == "a" + String(repeating: pair, count: 4))
    }

    @Test(arguments: ["བྷྲཱུྃ", "ש\u{5B8}\u{5BC}\u{5C1}\u{596}\u{5BD}"])
    func `only the display loses a fifth mark`(_ text: String) {
        let original = ObservedString(text)
        let shorter = String(text.unicodeScalars.dropLast())
        #expect(original.displayText == shorter)
        #expect(original.untrusted.utf8.elementsEqual(text.utf8))
        #expect(original != ObservedString(shorter))
    }

    /// Count on each letter. One conjunct can contain four viramas and still need its final vowel sign.
    /// Compare bytes so composing the Korean letters or dropping a selector would also fail.
    @Test(arguments: [
        "👩🏽\u{200D}❤\u{FE0F}\u{200D}💋\u{200D}👨🏻",
        "\u{1112}\u{1161}\u{11AB}\u{1100}\u{1173}\u{11AF}",
        "\u{915}\u{93E}\u{930}\u{94D}\u{924}\u{94D}\u{938}\u{94D}\u{928}\u{94D}\u{92F}\u{947}\u{928}",
        "က\u{103D}\u{103E}\u{102D}\u{102F}\u{102B}", // A spacing vowel sign after four nonspacing marks.
    ])
    func `emoji, conjoining letters, conjuncts and spacing vowels keep every scalar`(_ name: String) throws {
        let shown = try #require(ObservedString(name).displayText)
        #expect(shown.utf8.elementsEqual(name.utf8))
    }

    @Test func `emoji and their joiners are kept`() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(ObservedString("Backup \(family)").displayText == "Backup \(family)")
    }

    @Test func `scripts and emoji keep the joiners and variation selectors they need`() {
        let persian = "\u{0645}\u{06CC}\u{200C}\u{062E}\u{0648}\u{0627}\u{0647}\u{0645}" // with a zero-width non-joiner
        #expect(ObservedString(persian).displayText == persian)
        let heart = "Notes \u{2764}\u{FE0F}" // a variation selector asks for the emoji form
        #expect(ObservedString(heart).displayText == heart)
        let ideograph = "\u{8FBB}\u{E0100}" // an ideographic variation selector
        #expect(ObservedString(ideograph).displayText == ideograph)
    }

    /// A joiner that joins nothing would make two names that look alike differ.
    @Test(arguments: [
        ("Claude\u{200D} Code", "Claude Code"), ("Claude\u{200C} Code", "Claude Code"),
        ("Claude\u{200D}Code", "ClaudeCode"), ("\u{200D}Sight", "Sight"), ("Sight\u{200C}", "Sight"),
        ("\u{1F468}\u{200D}\u{200D}\u{1F469}", "\u{1F468}\u{1F469}"), (
            "\u{0645}\u{200C} \u{0645}",
            "\u{0645} \u{0645}"
        ),
        ("\u{1F468}\u{200B}\u{200D}\u{1F469}", "\u{1F468}\u{200D}\u{1F469}"),
    ] as [(String, String)])
    func `a joiner is kept only between two non-ASCII scalars that are not white space`(name: String, shown: String) {
        #expect(ObservedString(name).displayText == shown)
    }

    @Test func `a joiner after a variation selector still joins`() {
        let heartOnFire = "\u{2764}\u{FE0F}\u{200D}\u{1F525}"
        #expect(ObservedString(heartOnFire).displayText == heartOnFire)
    }

    @Test(arguments: [
        ("a \u{FE0F}b", "a b"), ("\u{FE0F}Sight", "Sight"), ("a\u{200D}\u{FE0F}", "a"), (
            "\u{2764}\u{FE0F}\u{FE0F}",
            "\u{2764}\u{FE0F}"
        ),
        ("#\u{FE0F}\u{20E3}", "#\u{FE0F}\u{20E3}"),
    ] as [(String, String)])
    func `a variation selector is kept only after a scalar it can vary`(name: String, shown: String) {
        #expect(ObservedString(name).displayText == shown)
    }

    /// Accepted cost of taking out tag characters (lead's ruling on M1-11).
    @Test func `a flag built from tag characters shows as a plain black flag`() {
        let england = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"
        #expect(ObservedString("Team \(england)").displayText == "Team \u{1F3F4}")
    }

    @Test func `the blank Braille pattern inside a readable name is kept`() {
        #expect(ObservedString("a\u{2800}b").displayText == "a\u{2800}b")
    }

    /// Default-ignorable code points draw nothing, so they could make two names look alike.
    @Test(arguments: [0x200B, 0x00AD, 0x034F, 0x2060, 0xFEFF, 0x3164, 0xFFA0, 0x115F, 0xE0041, 0xE007F, 0x180E])
    func `each invisible character inside a name is taken out`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(scalar.properties.isDefaultIgnorableCodePoint)
        #expect(ObservedString("Back\(Character(scalar))up").displayText == "Backup")
    }

    @Test func `a zero-width space inside a name is taken out, so two names that look alike are alike`() {
        #expect(ObservedString("Macintosh\u{200B} HD").displayText == ObservedString("Macintosh HD").displayText)
    }

    /// Nothing readable is a value, not words: the caller shows its own ("No readable name" in `SightUI`).
    @Test(arguments: [
        "", " ", "\u{202E}", "\u{0}\u{7}", "\n\t\r", "\u{2066}\u{2069} \u{200E}",
        "\u{200B}\u{200B}", "\u{00A0}", "\u{00A0}\u{202F}\u{2007}\u{3000}", "\u{FEFF}", "\u{3164}\u{3164}",
        "\u{E0041}\u{E0042}\u{E007F}", "\u{200B} \u{00A0}\u{FEFF}", "\u{200D}", "\u{200C}", "\u{FE0F}", "\u{E0100}",
        "\u{2800}", "\u{2800} \u{2800}", "\u{200D}\u{FE0F}\u{00A0}", " \u{200C} ", "\u{2800}\u{200D}\u{2800}",
        "\u{2800}\u{FE0F}",
    ])
    func `a name with nothing readable left is nil, never empty or blank`(name: String) {
        #expect(ObservedString(name).displayText == nil)
    }
}
