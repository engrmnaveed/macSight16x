// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The names an observed name must not pass for: the product's, macOS, every name in the agent registry, the leads of
/// the timeline and the status sentences, and the reader's "you".
///
/// **Reserved names.** A name is read as words: runs of letters and digits, split again where the case changes (a
/// lower-case letter before a capital, and a run of capitals before a capital and a lower-case letter, so
/// "ChatGPTHelper" is "Chat GPT Helper"), once the two joiners are taken out (U+200C and U+200D, which draw nothing,
/// ruling G3), compatibility forms (full-width, circled and mathematical letters among them) and accents are folded
/// and the multiplication sign is read as x; then case is folded. A name is marked when a leading
/// run of its words, joined, is a reserved name's words joined: "Mac OS Software Update", "mac os helper",
/// "ExampleAgent Helper", "16× Sight" and "SightHelper" are marked, and "Sightseeing" and "Mouse Cursor" are not. The
/// same holds after the name's vendor as leading words ("Apple macOS", or a registry entry's vendor). A word in
/// capitals
/// alone may end part-way, since its case changes are not written: "macOSX" reads as macOS, and so, past what a person
/// would read, does "SIGHTSEEING".
///
/// **Lead words.** A name is marked when its first word is "New", "Held", "Stopped" or "Busy" alone, or one of them
/// followed, past any white space, by something that is not a letter: "Held: …", "Held - …", "Stopped 1 connection from
/// …". The first word is the first run of letters and digits, so characters in front of it do not hide it (":New:",
/// "• Held: …", "“New: …"). "New York Times", "New Relic" and "Busy Bee" are not marked.
///
/// **The reader's word.** "You", which these sentences use for the person reading them ("You kept it stopped."), is
/// read as a lead word is (the lead's ruling N1 on M2-10), and more widely: a name whose first word is "you" is
/// marked whatever follows (ruling G5), since "You also sent 2.1 MB to GitHub." would undo N1 with two ASCII words.
/// The first word is the first run of letters and digits, as for the lead words. "You", "YOU", "You:", "You.",
/// "You 2", "You're", "You-Tube", "• You", "You also", "You and Zed" and "You Need A Budget" are marked; "YouTube",
/// "Yours", "Young", "Your App" and "Thank You" are not.
///
/// **Phrase starts.** A name is marked when its first two words are "a tool", "a program", "the tool" or "the
/// program": the words this package's own sentences start an actor with where they do not name it as it is ("A tool
/// Claude Code ran (npx)", "a program left over from Claude Code's session", "a program named …"), and the same with
/// "the" (ruling G5), so that a name cannot read as one of them and pin an act on another actor (the lead's ruling R4
/// on M2-10): "A tool Claude Code ran (npx)", "The tool Claude Code ran (npx)" and "a-program helper" are marked; "A
/// Toolbox", "Aprogram", "The Toolbox" and "A programmer's kit" are not.
///
/// This is wider than the registry's own test for two entries with one name (canonical equivalence, actors-and-agents
/// §3), on purpose: a mark never hides a name and is always true of the program, so marking too many costs words,
/// and marking too few could let a sentence say who did something falsely.
///
/// Stated limits: look-alike letters from other scripts (a Cyrillic "а"), letters with no decomposition (ø is not o and
/// a mark), digits for letters, and a reserved name, a lead, the reader's word or a phrase start inside a longer word
/// or after other words ("Zoom a tool Claude Code ran") are not caught, and an honest name that begins with a reserved
/// name's words is marked ("CursorSense" reads as Cursor Sense) while "macOSx", which ends in a lower-case letter after
/// capitals, is not. Such a name is still cleaned, cut and, if it is not ASCII, isolated. A name in which they follow
/// punctuation and a space ("Zoom: a tool Claude Code ran") stands in quotation marks instead
/// (`SentenceName.isQuoted`), and in the plain reading so does any of more than one word.
public struct ReservedNames: Sendable {
    /// A reserved name, and the vendor that may stand before it.
    struct Name {
        let name: String
        let vendor: String?

        init(_ name: String, vendor: String?) {
            self.name = name
            self.vendor = vendor
        }
    }

    /// A reserved name read as words and joined, and its vendor the same way.
    struct Joined {
        let name: String
        let vendor: String?
    }

    /// Every reserved name, joined.
    let names: [Joined]

    init(names: [Name]) {
        self.init(joined: names.compactMap { entry in
            let name = Self.words(entry.name).map(\.text).joined()
            guard !name.isEmpty else { return nil }
            let vendor = entry.vendor.map { Self.words($0).map(\.text).joined() }
            return Joined(name: name, vendor: vendor?.isEmpty == false ? vendor : nil)
        })
    }

    private init(joined names: [Joined]) {
        self.names = names
    }

    /// These names and those of some browsers of Sight's own list, for the words about that list alone
    /// (`SentenceContext.reserving(_:)`).
    func with(_ browsers: [BrowserEntry]) -> ReservedNames {
        let more = ReservedNames(names: browsers.map { Name($0.name.untrusted, vendor: nil) })
        return ReservedNames(joined: names + more.names)
    }

    /// For a single bundled registry. A stored day's sentences use `DayNames.reservedNames(bundled:)`.
    public init(registry: AgentRegistry) {
        self.init(entries: registry.entries)
    }

    /// The fixed names and each agent, bot and app with its vendor.
    init(entries: some Sequence<RegistryEntry>) {
        self.init(names: Self.fixed + entries.map { Name($0.name.untrusted, vendor: $0.vendor.untrusted) })
    }

    /// The fixed names alone, for when no registry could be read.
    public static let withoutRegistry = ReservedNames(names: fixed)

    /// The product's two names, and macOS after its maker.
    static let fixed = [
        Name(SightProduct.name, vendor: nil), Name(SightProduct.shortName, vendor: nil), Name("macOS", vendor: "Apple"),
    ]

    /// The leads of the copy guide's §3 and §4 ("New:", "Held:", "Stopped:", "Busy:") as their words alone, folded,
    /// and "you", the reader's word, read the same way.
    static let leads = ["new", "held", "stopped", "busy", "you"]

    /// The reader's word, which marks a name when it is the name's first word, whatever follows (ruling G5).
    static let reader = "you"

    /// The first two words of this package's actor phrases, folded: "A tool … ran (…)", "A program …", and the same
    /// with "the" (ruling G5), which reads as one of them: "The tool Claude Code ran (npx) talked to GitHub.".
    static let phraseStarts = [["a", "tool"], ["a", "program"], ["the", "tool"], ["the", "program"]]

    /// Whether `text` reads as a reserved name, starts as a lead does, has "you" as its first word, or starts as one
    /// of this package's actor phrases.
    func isReadAs(_ text: String) -> Bool {
        if Self.startsAsLead(text) {
            return true
        }
        let words = Self.words(text)
        if Self.phraseStarts.contains(where: { start in words.prefix(start.count).map(\.text) == start }) {
            return true
        }
        return names.contains { reserved in
            if Self.leadingRun(of: words, from: 0, is: reserved.name) {
                return true
            }
            guard let vendor = reserved.vendor else { return false }
            var joined = ""
            for index in words.indices {
                joined += words[index].text
                if joined == vendor {
                    return Self.leadingRun(of: words, from: index + 1, is: reserved.name)
                }
                guard vendor.hasPrefix(joined) else { return false }
            }
            return false
        }
    }

    /// Whether a leading run of `words` from `start`, joined, is `name`; a word in capitals alone may end part-way.
    static func leadingRun(of words: [Word], from start: Int, is name: String) -> Bool {
        var joined = ""
        for word in words[start...] {
            if word.isCapitals, (joined + word.text).hasPrefix(name) {
                return true
            }
            joined += word.text
            if joined == name {
                return true
            }
            guard name.hasPrefix(joined) else { return false }
        }
        return false
    }

    /// Whether the first word of `text`, folded, is a lead word alone, a lead word followed, past any white space, by
    /// something that is not a letter, or the reader's word followed by anything that is not a letter or a digit (so
    /// that "you" is the whole first word). Characters before the first letter or digit are skipped, so that a bullet,
    /// a quotation mark or a colon in front does not hide the lead.
    static func startsAsLead(_ text: String) -> Bool {
        let folded = Array(folded(text).folding(options: [.caseInsensitive], locale: nil).unicodeScalars)
        guard let first = folded.firstIndex(where: isLetterOrDigit) else { return false }
        let reader = Array(reader.unicodeScalars)
        if folded[first...].starts(with: reader) {
            let after = first + reader.count
            if after == folded.count || !isLetterOrDigit(folded[after]) {
                return true
            }
        }
        return leads.contains { lead in
            let word = Array(lead.unicodeScalars)
            guard folded[first...].starts(with: word) else { return false }
            var index = first + word.count
            while index < folded.count, folded[index].properties.isWhitespace {
                index += 1
            }
            return index == folded.count || !folded[index].properties.isAlphabetic
        }
    }

    /// Whether a scalar is part of a word: a letter or a digit.
    static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }
}

extension ReservedNames {
    /// A word of a name, folded, and whether it was written in capitals alone.
    struct Word {
        let text: String
        let isCapitals: Bool
    }

    /// The words a name reads as.
    static func words(_ text: String) -> [Word] {
        var words: [Word] = []
        var run: [Unicode.Scalar] = []
        for scalar in folded(text).unicodeScalars {
            if isLetterOrDigit(scalar) {
                run.append(scalar)
            } else {
                words += split(run)
                run = []
            }
        }
        return words + split(run)
    }

    /// The text with the two joiners taken out, compatibility forms and accents folded and the multiplication sign
    /// read as x. Case is kept, so that a run can be split where it changes.
    ///
    /// Display cleaning keeps a zero-width joiner or non-joiner between two characters that are not ASCII, which
    /// scripts and emoji need, but a joiner draws nothing: "Y", a mathematical "o", a joiner and a mathematical "u"
    /// draws as "You". So the reading takes both out before it looks for words (the lead's ruling G3 on M2-10).
    static func folded(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where !SentenceName.isJoiner(scalar) {
            scalars.append(scalar == "\u{D7}" ? "x" : scalar)
        }
        return String(scalars).precomposedStringWithCompatibilityMapping
            .folding(options: [.diacriticInsensitive], locale: nil)
    }

    /// A run of letters and digits split where its case changes, each part with its case folded.
    static func split(_ run: [Unicode.Scalar]) -> [Word] {
        guard !run.isEmpty else { return [] }
        var starts = [0]
        for index in run.indices.dropFirst() {
            let before = run[index - 1].properties
            let here = run[index].properties
            let after = index + 1 < run.count ? run[index + 1].properties : nil
            if before.isLowercase, here.isUppercase {
                starts.append(index)
            } else if before.isUppercase, here.isUppercase, after?.isLowercase == true {
                starts.append(index)
            }
        }
        return zip(starts, starts.dropFirst() + [run.count]).map { start, end in
            let part = run[start ..< end]
            let capitals = part.count { $0.properties.isUppercase }
            let text = String(String.UnicodeScalarView(part)).folding(options: [.caseInsensitive], locale: nil)
            return Word(text: text, isCapitals: capitals >= 2 && !part.contains { $0.properties.isLowercase })
        }
    }
}
