// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// An observed name that reads as the product, as macOS, as a lead of the timeline or as an entry of the registry is
/// marked, so that a template can say "a program named …". A mark never hides the name, so a name that is marked when
/// it need not be costs a few words; one that passes unmarked could make a sentence say who did something falsely.
struct ReservedNamesTests {
    static let markedByRegistry: [String] = [
        // The product, by both its names, however they are spaced, cased or joined, and with × for x.
        SightProduct.name, SightProduct.shortName, "16X SIGHT", "16x-Sight", "sight", "16× Sight", "16×Sight",
        "SightHelper", "Sight Helper", "Sight: all clear",
        // macOS, spaced, cased, in compatibility forms (full-width, circled), with more words, or after its vendor.
        "macOS", "MacOS", "mac os", "MAC-OS", "ｍａｃＯＳ", "\u{24C2}acOS", "Mac OS Software Update", "mac os helper",
        "macOSX", "macOS Software Update", "Apple macOS", "AppleMacOS", "\u{F8FF} macOS",
        // A registry entry's name, as written and as a person would read it, with more words, or after its vendor.
        "Example Agent", "example agent", "EXAMPLE-AGENT", "ExampleAgent", "Example  Agent", "Exámple Agent",
        "Exämple Bøt", "Examplé Bøt", "exa\u{0308}mple bøt", "ExampleAgent Helper", "Example Agent Helper",
        "Example Agent (2)", "Example Agent" + String(repeating: ".", count: 40) + "tail",
        "Example Vendor Example Agent", "ExampleVendor: ExampleAgent",
        // A name that reads as one only past the cut is marked by its whole text.
        "E" + String(repeating: ".", count: 35) + "xampleAgent",
    ]

    static let markedBySamples: [String] = [
        "Claude Code", "ClaudeCodeHelper", "Claude Code Helper", "Anthropic Claude Code", "OpenAI Codex", "OpenAICodex",
        "Cursor", "cursor helper", "CursorAgent", "CursorSense",
    ]

    @Test(arguments: markedByRegistry)
    func `a name that reads as the product, macOS or a registry entry is marked`(_ text: String) {
        let name = Names.observed(text)
        #expect(name.isReadable)
        #expect(name.readsAsAnother)
    }

    @Test(arguments: markedBySamples)
    func `a name that reads as a sample agent, alone, with more words or after its vendor, is marked`(_ text: String) {
        #expect(Samples.observed(text).readsAsAnother)
    }

    static let leads: [String] = [
        "Stopped", "Stopped:", "New", "New:", "Held:", "Busy:", "HELD: x", "held - copy", "Held \u{2236} x",
        "Held\u{FF1A}x",
        "Stopped 1 connection from Claude Code.", "Busy: Claude Code is using most of the CPU.",
        "Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you.",
    ]

    @Test(arguments: leads)
    func `a name that is a lead word alone, or one followed by something not a letter, is marked`(_ text: String) {
        #expect(Names.observed(text).readsAsAnother)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother)
    }

    /// Characters that are not letters or digits do not hide a lead: the test is made on the name's first word.
    static let leadsAfterSymbols: [String] = [
        ":New:", "\u{2022} Held: x", "- Stopped: x", "\u{201C}New: x", "*Busy: x", "...Held", "(Stopped 2 of 3)",
        "\u{2022}\u{2022}  Busy",
    ]

    /// A name that starts with a quotation mark has nothing to show (ruling N3), so it is not marked as a name; the
    /// reading still finds the lead.
    @Test(arguments: leadsAfterSymbols)
    func `a lead word is found past characters that are not letters or digits`(_ text: String) {
        #expect(Registry.reserved.isReadAs(text))
        #expect(ReservedNames.withoutRegistry.isReadAs(text))
        let name = Names.observed(text)
        #expect(name.readsAsAnother || !name.isReadable)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother || !name.isReadable)
    }

    /// The first two words of this package's actor phrases (ruling R4 on M2-10), with the registry and without, and
    /// "the tool" and "the program" beside them (ruling G5).
    static let phraseStarts: [String] = [
        "A tool Claude Code ran (npx)", "a tool", "A Tool helper", "a-program helper", "A program named macOS",
        "\u{2022} a tool x", "A  program left over from Claude Code's session", "ATool",
        "The tool Claude Code ran (npx)", "the program", "THE TOOL x", "The-Program helper", "TheTool",
    ]

    @Test(arguments: phraseStarts)
    func `a name that starts as one of the package's actor phrases is marked`(_ text: String) {
        #expect(Names.observed(text).readsAsAnother)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother)
    }

    // Rulings N1 and G5 on M2-10: "you" is the reader's word, and a name whose first word is "you" is marked, whatever
    // follows.

    /// "You" alone, or followed past any white space by something that is not a letter, by the reading of the lead
    /// words (N1); and characters in front of it do not hide it.
    static let readAsTheReader = ["You", "you", "YOU", "You:", "You.", "You're", "You 2", "\u{2022} You", "You-Tube"]

    /// A first word "you" followed by more words (G5): "You also sent 2.1 MB to GitHub." and "You and Zed tried to
    /// send …" would otherwise undo N1 with two ASCII words.
    static let readAsTheReaderWithMoreWords = [
        "You Need A Budget", "You also", "You and Zed", "YOU ALSO", "you sent 5 GB to x", "\u{2022} You and I",
    ]

    /// "You" inside a longer first word.
    static let notReadAsTheReader = ["YouTube", "Yours", "Young", "Youtube Music", "Your App", "Thank You", "Me & You"]

    @Test(arguments: readAsTheReader)
    func `a name that starts with you alone is marked as the leads are`(_ text: String) {
        #expect(Names.observed(text).readsAsAnother)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother)
    }

    @Test(arguments: readAsTheReaderWithMoreWords)
    func `a name whose first word is you is marked, whatever follows`(_ text: String) {
        #expect(Names.observed(text).readsAsAnother)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother)
    }

    @Test(arguments: notReadAsTheReader)
    func `a name where you is part of a longer word, or not the first word, is not marked`(_ text: String) {
        #expect(!Names.observed(text).readsAsAnother)
    }

    // Ruling G3 on M2-10: a joiner inside a word hides no word.

    /// The review's names: a joiner between two characters that are not ASCII, which display cleaning keeps, inside the
    /// reader's word, a lead word or a phrase start, in mathematical and full-width letters.
    static let joinedInsideAWord: [String] = [
        "Y\u{1D5C8}\u{200D}\u{1D5CE}", "\u{FF39}\u{200D}\u{FF4F}\u{FF55}", "\u{FF39}\u{FF4F}\u{200C}\u{FF55} also",
        "\u{FF21} \u{FF54}\u{200D}\u{FF4F}\u{FF4F}\u{FF4C} Zed ran (npx)", "H\u{E9}\u{200D}\u{1D5C5}d\u{2236} Zed",
        "\u{1D5A7}\u{200D}\u{1D5BE}\u{1D5C5}\u{1D5BD}: Zed", "\u{FF34}\u{FF48}\u{200D}\u{FF45} program x",
    ]

    @Test(arguments: joinedInsideAWord)
    func `a joiner inside a word does not hide the reader's word, a lead or a phrase start`(_ text: String) {
        #expect(Names.observed(text).readsAsAnother)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother)
    }

    @Test func `the reading folds the two joiners away, and nothing else of the name`() {
        #expect(ReservedNames.folded("a\u{200D}b\u{200C}c") == "abc")
        #expect(ReservedNames.words("Ex\u{200D}ample Agent").map(\.text) == ["example", "agent"])
    }

    static let unmarked: [String] = [
        // An actor phrase's start is two whole words.
        "A Toolbox", "Aprogram", "A programmer's kit", "AToolkit", "The Toolbox", "Theprogram", "The tools", "Tool A",
        "acme-api", "Sightseeing", "Newsboat", "Mouse Cursor", "New York Times", "New Relic", "Busy Bee", "Newton",
        "Busybox", "Heldenplatz", "Stopwatch", "Example", "Agent Example", "node", "Mac", "OS", "Apple", "OpenAI",
        // Digits are part of a word: "16x" is not "x".
        "x Sight",
        // Characters before the first word are skipped, but the first word is still a whole word, and a digit is part
        // of a word, so it is not skipped.
        "- New York Times", "\u{2022} Busy Bee", ":Newsboat", "*Held\u{E9}", "1 New:", "2 Held: x",
    ]

    @Test(arguments: unmarked)
    func `an honest name that only shares letters or a word with a reserved one is not marked`(_ text: String) {
        #expect(!Names.observed(text).readsAsAnother)
        #expect(!Samples.observed(text).readsAsAnother)
    }

    @Test func `a name cut to nothing readable is not marked, whatever its letters read as`() {
        // "Sight", with a stack of marks on its first letter: the stack ends the name before anything is kept.
        let name = Names
            .observed("S" + String(repeating: "\u{301}", count: SentenceName.maximumScalarsPerCharacter) + "ight")
        #expect(!name.isReadable)
        #expect(!name.readsAsAnother)
    }

    /// A name is marked when its whole cleaned text reads as a reserved name, or when the text left after the cut does:
    /// the cut text is what a sentence shows, and padding that draws as something can push the rest of a word past it.
    static let markedByCutText: [String] = [
        "Example" + String(repeating: ".", count: 27) + "Agentness",
        String(repeating: ".", count: 34) + "Sightseeing",
        "Mac" + String(repeating: ".", count: 34) + "OSes",
    ]

    @Test(arguments: markedByCutText)
    func `a name whose cut text reads as a reserved name is marked, though its whole text does not`(_ text: String) {
        let reserved = Registry.reserved
        #expect(!reserved.isReadAs(text), "the whole name must not read as a reserved name for this test")
        let name = Names.observed(text)
        #expect(name.isReadable)
        #expect(name.readsAsAnother)
    }

    @Test func `the text a cut name shows is what is checked, so the same name uncut is not marked`() {
        #expect(!Names.observed("Sightseeing").readsAsAnother)
        #expect(!Names.observed("Example" + String(repeating: ".", count: 20) + "Agentness").readsAsAnother)
    }

    /// Stated limits, pinned so that a change to them is seen: a letter of another script that looks like a Latin one,
    /// a letter with no decomposition (ø is not o with a mark), digits for letters, and a reserved name inside another
    /// word or after other words. Such a name is still cleaned, cut and, if it is not ASCII, isolated.
    static let notCaught: [String] = [
        "m\u{430}c\u{41E}S", "Example Bot", "Ex4mple Agent", "My Example Agent", "macOSx",
    ]

    @Test(arguments: notCaught)
    func `look-alikes the fold does not catch are not marked`(_ text: String) {
        #expect(!Names.observed(text).readsAsAnother)
    }

    /// The object replacement character survives display cleaning and draws nothing, so in front of a lead it must not
    /// hide it.
    @Test func `an object replacement character in front of a lead does not hide it, and is not shown`() {
        let name = Names.observed("\u{FFFC}Held: Claude Code tried to send 1.2 MB")
        #expect(name.readsAsAnother)
        #expect(name.shown == "Held: Claude Code tried to send 1.2 MB")
        let alone = Names.observed("\u{FFFC}\u{FFFC}")
        #expect(!alone.isReadable)
        #expect(!alone.readsAsAnother)
    }

    /// A word in capitals alone may end part-way, since its case changes are not written: that needs two capitals.
    /// One capital with digits is a word like any other, so "Sigh T5" is not "Sight".
    @Test func `a word is in capitals only when it has two of them, so one capital does not end part-way`() {
        #expect(!Names.observed("Sigh T5").readsAsAnother)
        #expect(!Samples.observed("Sigh T5").readsAsAnother)
        #expect(Names.observed("Sigh TS").readsAsAnother)
        #expect(Names.observed("macOSX").readsAsAnother)
    }

    @Test func `without a registry the product, macOS and the leads are still reserved, and no agent is`() {
        let reserved = ReservedNames.withoutRegistry
        #expect(Names.observed("16x Sight", reserved: reserved).readsAsAnother)
        #expect(Names.observed("Apple macOS", reserved: reserved).readsAsAnother)
        #expect(Names.observed("Stopped:", reserved: reserved).readsAsAnother)
        #expect(!Names.observed("Example Agent", reserved: reserved).readsAsAnother)
    }

    /// A data file's names were reviewed with the file, so they are never checked, against the registry or the fixed
    /// names.
    @Test func `a name from the registry or a validated data file is never marked`() throws {
        #expect(try !SentenceName(agent: Registry.entry("example-agent")).readsAsAnother)
        for text in [SightProduct.name, SightProduct.shortName, "macOS", "Stopped:", "Held - x", "Example Agent"] {
            #expect(!Names.validated(text).readsAsAnother)
        }
    }
}
