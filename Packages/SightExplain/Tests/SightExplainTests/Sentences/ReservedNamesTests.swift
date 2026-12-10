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
        // A name that reads as one only past the cut: the mark is decided on the whole name.
        "E" + String(repeating: ".", count: 35) + "xampleAgent",
    ]

    static let markedBySamples: [String] = [
        "Claude Code", "ClaudeCodeHelper", "Claude Code Helper", "Anthropic Claude Code", "OpenAI Codex", "OpenAICodex",
        "Cursor", "cursor helper", "CursorAgent",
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

    @Test(arguments: leadsAfterSymbols)
    func `a lead word is found past characters that are not letters or digits`(_ text: String) {
        #expect(Names.observed(text).readsAsAnother)
        #expect(Names.observed(text, reserved: .withoutRegistry).readsAsAnother)
    }

    static let unmarked: [String] = [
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

    /// Stated limits, pinned so that a change to them is seen: a letter of another script that looks like a Latin one,
    /// a letter with no decomposition (ø is not o with a mark), digits for letters, and a reserved name inside another
    /// word or after other words. A name that reads as a reserved one only once it is cut is not marked either, since
    /// the mark is decided on the whole name. Such a name is still cleaned, cut and, if it is not ASCII, isolated.
    static let notCaught: [String] = [
        "m\u{430}c\u{41E}S", "Example Bot", "Ex4mple Agent", "My Example Agent",
        "Example" + String(repeating: ".", count: 27) + "Agentness",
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
