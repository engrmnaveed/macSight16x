// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// An observed name that reads as the product, as macOS, as a lead of the timeline or as an entry of the registry is
/// marked, so that a template can say "an app named …". A mark never hides the name, so a name that is marked when it
/// need not be costs a few words; one that passes unmarked could make a sentence say who did something falsely.
struct ReservedNamesTests {
    static let marked: [String] = [
        // The product, by both its names.
        SightProduct.name, SightProduct.shortName, "16X SIGHT", "16x-Sight", "sight",
        // macOS, however it is spaced or cased, and in compatibility forms: full-width, circled.
        "macOS", "MacOS", "mac os", "MAC-OS", "ｍａｃＯＳ", "\u{24C2}acOS",
        // The timeline's leads and the status sentences that start like one.
        "Stopped:", "Stopped", "New:", "Held:", "Busy:",
        "Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you.",
        "Stopped 3 connections from Codex",
        // A registry entry's name, as written and as a person would read it.
        "Example Agent", "example agent", "EXAMPLE-AGENT", "ExampleAgent", "Example  Agent", "Exámple Agent",
        "Exämple Bøt", "Examplé Bøt", "exa\u{0308}mple bøt",
        // Its words with more after them.
        "Example Agent Helper", "Example Agent (2)", "macOS Software Update", "Sight: all clear",
        "Example Agent" + String(repeating: ".", count: 40) + "tail",
        // A name that reads as one only once it is cut: 39 characters end in "Agent", and the word goes on.
        "Example" + String(repeating: ".", count: 27) + "Agentness",
    ]

    @Test(arguments: marked)
    func `a name that reads as the product, macOS, a lead or a registry entry is marked`(_ text: String) {
        let name = Names.observed(text)
        #expect(name.isReadable)
        #expect(name.readsAsAnother)
    }

    static let unmarked: [String] = [
        "acme-api", "Sightseeing", "Newsboat", "Example", "Agent Example", "Codex", "node",
        "Stopwatch", "Mac", "OS",
        // Digits are part of a word: "16x" is not "x".
        "x Sight",
    ]

    @Test func `a name cut to nothing readable is not marked, whatever its letters read as`() {
        // "Sight", with a stack of marks on its first letter: the stack ends the name before anything is kept.
        let name = Names
            .observed("S" + String(repeating: "\u{301}", count: SentenceName.maximumScalarsPerCharacter) + "ight")
        #expect(!name.isReadable)
        #expect(!name.readsAsAnother)
    }

    @Test(arguments: unmarked)
    func `a name that only shares letters or a word with a reserved one is not marked`(_ text: String) {
        #expect(!Names.observed(text).readsAsAnother)
    }

    /// Stated limits, pinned so that a change to them is seen: a letter of another script that looks like a Latin one,
    /// a letter with no decomposition (ø is not o with a mark), digits for letters, and a reserved name inside another.
    /// Such a name is still cleaned, cut and, if it is not ASCII, isolated.
    static let notCaught: [String] = [
        "m\u{430}c\u{41E}S", "Example Bot", "Ex4mple Agent", "My Example Agent",
    ]

    @Test(arguments: notCaught)
    func `look-alikes the fold does not catch are not marked`(_ text: String) {
        #expect(!Names.observed(text).readsAsAnother)
    }

    @Test func `without a registry the product, macOS and the leads are still reserved, and no agent is`() {
        let reserved = ReservedNames.withoutRegistry
        #expect(Names.observed("16x Sight", reserved: reserved).readsAsAnother)
        #expect(Names.observed("macOS", reserved: reserved).readsAsAnother)
        #expect(Names.observed("Stopped:", reserved: reserved).readsAsAnother)
        #expect(!Names.observed("Example Agent", reserved: reserved).readsAsAnother)
    }

    @Test func `a name made from the registry entry itself is never marked`() throws {
        #expect(try !SentenceName(agent: Registry.entry("example-agent")).readsAsAnother)
    }
}
