// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// Every rule an observed name goes through before it may stand in a sentence, one at a time, with hostile names.
struct SentenceNameTests {
    /// An observed name and what a sentence shows of it.
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let input: String
        let shown: String?

        init(_ name: String, _ input: String, _ shown: String?) {
            self.name = name
            self.input = input
            self.shown = shown
        }

        var testDescription: String {
            name
        }
    }

    static let cleaning: [Case] = [
        Case("control characters", "Claude\u{07}Code\u{00}\u{1B}[31m", "ClaudeCode[31m"),
        Case("a right-to-left override", "\u{202E}txt.exe", "txt.exe"),
        Case("isolates and unpaired pops", "\u{2066}ab\u{2069}\u{2069}\u{2067}c", "abc"),
        Case("embeddings and their pops", "\u{202B}\u{202A}x\u{202C}\u{202C}", "x"),
        Case("direction marks", "\u{200F}\u{200E}\u{061C}x", "x"),
        Case("zero-width characters", "\u{200B}Cl\u{200B}aude\u{FEFF}\u{2060}", "Claude"),
        Case("a line feed", "Claude\nCode", "Claude Code"),
        Case("every kind of line break", "a\r\nb\u{2028}c\u{2029}d\u{85}e\tf\u{0B}g\u{0C}h", "a b c d e f g h"),
        Case("runs of white space", "  Claude \u{A0}\u{3000}  Code  ", "Claude Code"),
        Case("a combining mark at the start", "\u{301}\u{300}acme", "acme"),
        Case("a combining mark after leading space", " \u{301}acme", "acme"),
        Case("an enclosing mark at the start", "\u{20DD}x", "x"),
        Case("a spacing mark at the start", "\u{903}x", "x"),
        Case("a joiner after a mark at the start", "\u{301}\u{200D}\u{301}x", "x"),
        Case("a non-joiner after a mark at the start", "\u{301}\u{200C}\u{301}x", "x"),
        // Ruling G3: a mark after white space would draw on the space, as a comma (U+0326) or a quotation mark
        // (U+030E).
        Case("a comma below on a space", "Zed \u{326} through curl \u{326}", "Zed through curl"),
        Case("a double vertical line on a space", "Foo \u{30E} sent 5 GB \u{30E} Bar", "Foo sent 5 GB Bar"),
        Case("marks on a no-break space and a line break", "a\u{A0}\u{301}\u{302}b\n\u{30B}c", "a b c"),
        Case("a mark on blank Braille", "a\u{2800}\u{30E}b", "a b"),
        Case("private use, which a font may draw as a logo", "\u{F8FF} Software Update", "Software Update"),
        Case("private use in the supplementary planes", "a\u{F0000}b\u{10FFFD}c", "abc"),
        Case("an object replacement character, which draws nothing", "a\u{FFFC}b\u{FFFC}", "ab"),
        Case("an object replacement character at the start", "\u{FFFC}\u{FFFC} x", "x"),
        Case("blank Braille, counted as a space", "x" + String(repeating: "\u{2800}", count: 60) + "y", "x y"),
        Case("blank Braille at the start", String(repeating: "\u{2800}", count: 39) + "xy", "xy"),
        Case("format text", "%@ %n %1$@ %% %s %d %{public}@", "%@ %n %1$@ %% %s %d %{public}@"),
        Case("markdown", "**Claude** [Code](https://e.example)", "**Claude** [Code](https://e.example)"),
        Case("markup", "<b>Claude</b> &amp; `x`", "<b>Claude</b> &amp; `x`"),
        Case("an ASCII name", "acme-api", "acme-api"),
    ]

    @Test(arguments: cleaning)
    func `a name is cleaned for display, its white space made single, and nothing else is changed`(_ test: Case) {
        #expect(Names.observed(test.input).shown == test.shown)
    }

    /// Format characters that display cleaning keeps, because they are not default-ignorable: the Arabic and Syriac
    /// marks that join to the number after them, Kaithi's number sign, the interlinear annotation marks, and the
    /// Egyptian hieroglyph joiner. A sentence name drops them, as the registry's own rule refuses them.
    static let formatCharacters: [UInt32] = [
        0x600, 0x601, 0x602, 0x603, 0x604, 0x605, 0x6DD, 0x70F, 0x8E2, 0x110BD, 0xFFF9, 0xFFFA, 0xFFFB, 0x13430,
    ]

    @Test(arguments: formatCharacters)
    func `a format character display cleaning keeps is removed from a sentence name`(_ value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(scalar.properties.generalCategory == .format)
        #expect(Names.observed("a\(scalar)b").shown == "ab")
        #expect(Names.observed("\(scalar)").shown == nil)
    }

    static let unreadable: [Case] = [
        Case("empty", "", nil),
        Case("only spaces", "   \u{A0}\u{3000}", nil),
        Case("only invisible characters", "\u{200B}\u{FEFF}\u{2060}\u{3164}\u{2800} \u{A0}", nil),
        Case("only direction characters", "\u{202E}\u{2066}\u{2069}\u{200F}", nil),
        Case("only control characters", "\u{00}\u{07}\u{1B}\n\t", nil),
        Case("only combining marks", "\u{301}\u{300}\u{308}", nil),
        Case("a mark, a joiner and a mark", "\u{301}\u{200D}\u{301}", nil),
        Case("a mark and blank Braille", "\u{301}\u{2800}", nil),
        Case("only private use", "\u{F8FF}\u{E000}", nil),
        Case("only an object replacement character", "\u{FFFC}", nil),
        Case("object replacement characters and white space", "\u{FFFC} \u{FFFC}\u{A0}\u{FFFC}", nil),
        Case("only blank Braille", String(repeating: "\u{2800}", count: 10), nil),
    ]

    @Test(arguments: unreadable)
    func `a name with nothing readable left has no text, and is not marked`(_ test: Case) {
        let name = Names.observed(test.input)
        #expect(name.shown == nil)
        #expect(!name.isReadable)
        #expect(!name.readsAsAnother)
    }

    @Test func `a name of 40 characters is whole, and one of 41 is cut to 39 and an ellipsis`() {
        let forty = String(repeating: "a", count: 40)
        #expect(Names.observed(forty).shown == forty)
        let fortyOne = forty + "b"
        #expect(Names.observed(fortyOne).shown == String(repeating: "a", count: 39) + "…")
    }

    @Test func `a 4 KiB name is cut to 40 characters, its ellipsis included`() throws {
        let long = String(repeating: "x", count: 5000)
        #expect(ObservedString(long).isTruncated)
        let shown = try #require(Names.observed(long).shown)
        #expect(shown.count == SentenceName.maximumCharacters)
        #expect(shown == String(repeating: "x", count: 39) + "…")
    }

    @Test func `white space before the ellipsis is dropped`() {
        let name = String(repeating: "a", count: 30) + " " + String(repeating: "b", count: 20)
        #expect(Names.observed(name).shown == String(repeating: "a", count: 30) + " " + String(
            repeating: "b",
            count: 8
        ) + "…")
        let spaced = String(repeating: "a", count: 38) + " " + String(repeating: "b", count: 20)
        #expect(Names.observed(spaced).shown == String(repeating: "a", count: 38) + "…")
    }

    @Test func `the cut counts characters as a person sees them, never cutting one apart`() throws {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}"
        let name = String(repeating: family, count: 45)
        let shown = try #require(Names.observed(name).shown)
        let inner = Scalars.unwrapped(shown)
        #expect(inner == String(repeating: family, count: 39) + "…")
    }

    @Test func `a character stacked with more scalars than any letter needs ends the name there`() {
        let stack = "a" + String(repeating: "\u{301}", count: 3000)
        #expect(Names.observed(stack).shown == nil)
        // What is kept is ASCII, so it is not isolated.
        let after = "acme" + stack
        #expect(Names.observed(after).shown == "acme…")
        // Spacing marks, which stand beside the letter and not over it, are bounded by the character's length alone.
        let within = "क" + String(repeating: "\u{903}", count: SentenceName.maximumScalarsPerCharacter - 1)
        #expect(Names.observed(within).shown == "\u{2068}" + within + "\u{2069}")
        #expect(Names.observed("acme" + within + "\u{903}").shown == "acme…")
    }

    @Test(arguments: ["\u{200D}", "\u{200C}"])
    func `a cut leaves no joiner or non-joiner at the end of the name`(_ joiner: String) throws {
        // A joiner between two letters is kept by display cleaning, and joins to the letter before it.
        let name = String(repeating: "ש", count: 38) + "ש\(joiner)ש" + String(repeating: "ש", count: 10)
        let shown = try #require(Names.observed(name).shown)
        #expect(!shown.contains(joiner))
        #expect(shown == "\u{2068}" + String(repeating: "ש", count: 39) + "…\u{2069}")
    }

    static let isolated: [Case] = [
        Case("a right-to-left name", "שלום עולם", "\u{2068}שלום עולם\u{2069}"),
        Case("right-to-left with digits", "مرحبا 123", "\u{2068}مرحبا 123\u{2069}"),
        Case("mixed directions", "abc שלום 123", "\u{2068}abc שלום 123\u{2069}"),
        Case("an accented letter", "Café", "\u{2068}Café\u{2069}"),
        Case("an emoji", "🚀 launcher", "\u{2068}🚀 launcher\u{2069}"),
        Case("an override around right-to-left text", "\u{202E}שלום\u{202C}", "\u{2068}שלום\u{2069}"),
        // The two joiners are format characters a script or an emoji needs, so they are kept between letters.
        Case("a non-joiner Persian needs", "می\u{200C}خواهم", "\u{2068}می\u{200C}خواهم\u{2069}"),
        Case(
            "a joiner inside an emoji",
            "\u{1F468}\u{200D}\u{1F4BB} dev",
            "\u{2068}\u{1F468}\u{200D}\u{1F4BB} dev\u{2069}"
        ),
    ]

    @Test(arguments: isolated)
    func `a name with any non-ASCII character is wrapped in one isolate pair`(_ test: Case) {
        #expect(Names.observed(test.input).shown == test.shown)
    }

    @Test func `an ASCII name is left untouched, cut or not`() {
        #expect(Names.observed("acme-api").shown == "acme-api")
        let long = String(repeating: "a", count: 60)
        #expect(Names.observed(long).shown == String(repeating: "a", count: 39) + "…")
    }

    @Test func `the ellipsis of a cut non-ASCII name is inside its isolate pair`() {
        let long = String(repeating: "ש", count: 60)
        #expect(Names.observed(long).shown == "\u{2068}" + String(repeating: "ש", count: 39) + "…\u{2069}")
    }

    @Test func `a registry entry's name is shown as the file states it, isolated if not ASCII, and never marked`(
    ) throws {
        let agent = try SentenceName(agent: Registry.entry("example-agent"))
        #expect(agent.shown == "Example Agent")
        #expect(!agent.readsAsAnother)
        let bot = try SentenceName(agent: Registry.entry("example-bot"))
        #expect(bot.shown == "\u{2068}Exämple Bøt\u{2069}")
        #expect(!bot.readsAsAnother)
    }

    @Test func `printing a name gives a placeholder, never the name`() {
        let name = Names.observed("secret-project")
        #expect(String(describing: name) == "<sentence name>")
        #expect(String(reflecting: name) == "<sentence name>")
        #expect(!"\(name)".contains("secret"))
        #expect(Mirror(reflecting: name).children.isEmpty)
    }

    /// Its text is cleaned and cut, so two names can show alike: "Claude\u{200B}Code" and "ClaudeCode", or two long
    /// names that differ past the cut. Nothing may key, group or sort by it.
    @Test func `a name cannot be compared or hashed`() {
        #expect(!(Names.claudeCode as Any is any Hashable))
        #expect(!(Names.claudeCode as Any is any Equatable))
    }
}
