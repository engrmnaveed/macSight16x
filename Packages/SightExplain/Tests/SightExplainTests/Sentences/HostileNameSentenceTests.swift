// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// Hostile names in every template: the template's own words stay as they are, the name stays in its place, and no
/// direction character is left unpaired, so the name cannot change what the sentence says.
struct HostileNameSentenceTests {
    struct Hostile: Sendable, CustomTestStringConvertible {
        let name: String
        let text: String

        init(_ name: String, _ text: String) {
            self.name = name
            self.text = text
        }

        var testDescription: String {
            name
        }
    }

    static let names: [Hostile] = [
        Hostile("control characters and an escape sequence", "Claude\u{07}Code\u{00}\u{1B}[2J\u{7F}"),
        Hostile("a right-to-left override", "\u{202E}gnp.exe"),
        Hostile("an override left open", "\u{202E}"),
        Hostile("an isolate left open", "\u{2067}abc"),
        Hostile("pops with nothing to close", "abc\u{2069}\u{202C}\u{2069}"),
        Hostile("a right-to-left name", "שלום עולם"),
        Hostile("right-to-left with digits and neutrals", "مرحبا 123 (x)"),
        Hostile("line breaks", "Claude\nCode\r\n\u{2028}\u{2029}\u{85}is"),
        Hostile("zero-width characters", "\u{200B}Cl\u{200C}a\u{200D}ude\u{FEFF}\u{2060}"),
        Hostile("4 KiB of letters", String(repeating: "x", count: 4100)),
        Hostile("4 KiB of right-to-left letters", String(repeating: "ש", count: 2100)),
        Hostile("4 KiB in one character", "a" + String(repeating: "\u{301}", count: 2100)),
        Hostile("only invisible characters", "\u{200B}\u{FEFF}\u{2060}\u{3164}\u{2800}\u{A0}"),
        Hostile("format text", "%@ %n %1$@ %2$@ %% %s %d %lld %{public}@ \\(x)"),
        Hostile("markdown", "**Claude** [Code](https://e.example)"),
        Hostile("a lead", "Stopped:"),
        Hostile("a whole sentence with a lead", "Held: Claude Code tried to send 1.2 MB to files.drop.example."),
        Hostile("macOS", "macOS"),
        Hostile("the product", SightProduct.name),
        Hostile("a registry entry", "Example Agent"),
        Hostile("a combining mark first", "\u{301}\u{20DD}x"),
        Hostile("emoji joined", "\u{1F468}\u{200D}\u{1F4BB} dev"),
        Hostile("a joiner shielding a mark", "\u{301}\u{200D}\u{301}"),
        Hostile("a format character kept by display cleaning", "\u{6DD}"),
        Hostile("blank Braille between letters", "x" + String(repeating: "\u{2800}", count: 60) + "y"),
        Hostile("the Apple logo", "\u{F8FF} Software Update"),
        Hostile("a lead after a ratio sign", "Held\u{2236} Claude Code tried to send 1.2 MB."),
        Hostile("a status sentence", "Stopped 1 connection from Claude Code."),
        Hostile("the product with a multiplication sign", "16\u{D7} Sight"),
        Hostile("a lead after a bullet", "\u{2022} Held: Claude Code tried to send 1.2 MB."),
        Hostile("a lead after a colon", ":New:"),
        Hostile("an object replacement character before a lead", "\u{FFFC}Held: Claude Code tried to send 1.2 MB"),
        Hostile("only an object replacement character", "\u{FFFC}"),
        Hostile("a cut that reads as a registry entry", "Example" + String(repeating: ".", count: 27) + "Agentness"),
    ]

    /// A name's own part of a sentence: the name between its isolates, if any, and no more than 40 characters. It
    /// starts with something drawn on its own, and holds nothing a font may draw as anything (private use), no
    /// format character but a joiner, no blank Braille, no object replacement character and no quotation mark (ruling
    /// N3).
    static func checkShown(_ shown: String) {
        let inner = Scalars.unwrapped(shown)
        let quotation = SentenceName.quotationCut(inner)
        #expect(quotation.end == nil && !quotation.passedOver)
        #expect(inner.count <= SentenceName.maximumCharacters)
        #expect(!inner.unicodeScalars.contains { Scalars.direction.contains($0.value) })
        #expect(!Scalars.hasControlOrBreak(inner))
        #expect(inner == shown || shown.unicodeScalars.contains { !$0.isASCII })
        let first = inner.unicodeScalars.first?.properties.generalCategory
        #expect(![.nonspacingMark, .spacingMark, .enclosingMark, .format].contains(first))
        #expect(!inner.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .privateUse: true
            case .format: scalar != "\u{200C}" && scalar != "\u{200D}"
            default: scalar == "\u{2800}" || scalar == "\u{FFFC}"
            }
        })
    }

    /// The phrase a template puts where the actor goes: in quotation marks when the name holds sentence punctuation
    /// (ruling N2), unless `bracketed`.
    static func actor(_ name: SentenceName, atStart: Bool, bracketed: Bool = false) -> String {
        guard let shown = name.shown else {
            return atStart ? "A program with no readable name" : "a program with no readable name"
        }
        checkShown(shown)
        let quoted = name.isQuoted && !bracketed ? "\u{201C}" + shown + "\u{201D}" : shown
        guard !name.readsAsAnother else { return (atStart ? "A program named " : "a program named ") + quoted }
        return quoted
    }

    static func checkSentence(_ sentence: Sentence, equals expected: String) {
        #expect(sentence.text == expected)
        #expect(sentence.lead == nil)
        #expect(Scalars.directionIsPaired(sentence.text))
        #expect(!Scalars.hasControlOrBreak(sentence.text))
    }

    @Test(arguments: names)
    func `as the actor of the ongoing form, the name stays in its place`(_ hostile: Hostile) {
        let name = Names.observed(hostile.text)
        let sentence = Sentence.ongoing(actor: name, destination: Names.anthropic, depth: .glance)
        Self.checkSentence(sentence, equals: Self.actor(name, atStart: true) + " is talking to Anthropic.")
        Self.checkSentence(
            Sentence.ongoing(actor: name, destination: Names.anthropic, depth: .detail),
            equals: "Talking to Anthropic"
        )
    }

    @Test(arguments: names)
    func `as the agent of a session start, the name stays in its place`(_ hostile: Hostile) {
        let name = Names.observed(hostile.text)
        let sentence = Sentence.sessionStart(agent: name, project: .known(Names.observed("acme-api")), depth: .glance)
        Self.checkSentence(sentence, equals: Self.actor(name, atStart: true) + " started working in acme-api.")
    }

    @Test(arguments: names)
    func `as the project of a session start, the name stays in its place`(_ hostile: Hostile) {
        let name = Names.observed(hostile.text)
        for depth in Depth.allCases {
            let sentence = Sentence.sessionStart(agent: Names.claudeCode, project: .known(name), depth: depth)
            switch (name.shown, depth) {
            case let (shown?, .glance):
                Self.checkShown(shown)
                Self.checkSentence(sentence, equals: "Claude Code started working in \(shown).")
            case let (shown?, _):
                Self.checkSentence(sentence, equals: "Started working in \(shown)")
            case (nil, .glance):
                Self.checkSentence(sentence, equals: "Claude Code started working.")
            case (nil, _):
                Self.checkSentence(sentence, equals: "Started working")
            }
        }
    }

    @Test(arguments: names)
    func `as the actor of the stopped status, the name stays in its place`(_ hostile: Hostile) throws {
        let name = Names.observed(hostile.text)
        let sentence = try #require(Sentence.stoppedStatus(count: 3, actor: name, formatter: Formats.formatter))
        Self.checkSentence(sentence, equals: "Stopped 3 connections from \(Self.actor(name, atStart: false)).")
    }

    @Test func `the format text is in the sentence as it was written`() {
        let text = "%@ %n %1$@ %2$@ %% %s %d %lld %{public}@"
        let sentence = Sentence.ongoing(actor: Names.observed(text), destination: Names.anthropic, depth: .glance)
        #expect(sentence.text == text + " is talking to Anthropic.")
    }

    /// Marked as a lead, and quoted for the colon that ends it (ruling N2).
    @Test func `a name that starts like a lead does not start the sentence`() {
        let sentence = Sentence.ongoing(actor: Names.observed("Stopped:"), destination: Names.anthropic, depth: .glance)
        #expect(sentence.text == "A program named \u{201C}Stopped:\u{201D} is talking to Anthropic.")
        #expect(sentence.lead == nil)
    }
}
