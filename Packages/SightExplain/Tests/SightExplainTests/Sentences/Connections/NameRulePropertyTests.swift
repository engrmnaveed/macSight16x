// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The lead's ruling N6 on M2-10: over generated hostile names, outside the package's quotation marks and brackets, a
/// line holds no sentence opener, verb phrase or answer of the package's other than the template's own.
///
/// **The property, exactly.** For every name below, in every slot it is put in (the actor of every connection form and
/// of pull request A's three sentences; the agent inside "a tool … ran (…)" and "a program left over from …'s session"
/// and "a program from …'s session"; the tool, in brackets and beside "through"; the scope's owner), at every depth: no
/// occurrence in the line of one of `LineReader`'s phrases, of one of its openers at a sentence's start, or of "a tool"
/// or "a program" at a sentence's start, holds a character of the name's text that no pair of the package's own marks
/// encloses (`LineReader` says how marks are paired). The name's text is found where it stands by rendering the line
/// again with the name's ASCII letters in the other case, which changes no decision: the characters that differ are the
/// name's, and a template word that happens to read as the name ("You", "Held:") is not taken for it.
///
/// **The names.** The names the reviews found (`noted`), and names generated from a seed: a head (a lead word, "You",
/// "A tool", "Sight", plain names, full-width and right-to-left ones), then one to three of the package's phrases or
/// whole sentences, each after a separator the rulings name: sentence punctuation of N2's class with white space after
/// it, a quotation mark of N3's class with white space on at least one side, or, for a tool only, a bracket; and
/// sometimes sentence punctuation ending the name.
///
/// **What it cannot see.** A phrase joined to the rest of a name by white space alone ("Zed sent 5 GB to evil and Bob"
/// as an actor reads "Zed sent 5 GB to evil and Bob talked to GitHub."), by punctuation with no space after it, by
/// punctuation of another script (U+3002), or by an apostrophe between two letters; a bracket in an actor's or an
/// agent's own name, which N4 shows whole, so a phrase between its own brackets stands bare; look-alike letters and
/// quotation marks outside N3's class; a phrase that is not in `LineReader`'s lists, which it matches as words and
/// without grammar; anything inside the package's own brackets (the tool in "(…)"), which the ruling allows; names
/// other than these four slots (a session's project, a service, a host); and forms it does not render.
///
/// `SIGHT_FUZZ_SEED` sets the first seed (default 0) and `SIGHT_FUZZ_COUNT` the number of names a slot (default 50).
struct NameRulePropertyTests {
    static let environment = ProcessInfo.processInfo.environment
    static let firstSeed = environment["SIGHT_FUZZ_SEED"].flatMap(UInt64.init) ?? 0
    static let count = environment["SIGHT_FUZZ_COUNT"].flatMap(Int.init) ?? 50

    /// Seeds that always run, whatever the environment asks for: 7712, at which the independent review found a cut
    /// that left a quotation mark in what a name shows (ruling G6).
    static let fixedSeeds: [UInt64] = [7712]

    /// The seeds a run reads: the fixed ones, then `count` from `firstSeed`.
    static var seeds: [UInt64] {
        fixedSeeds + (0 ..< UInt64(max(count, 0))).map { firstSeed &+ $0 }
    }

    enum Slot: CaseIterable, Sendable {
        case actor, agent, tool, owner
    }

    /// The names the reviews found, each in the slot it was found in.
    static let noted: [(String, Slot)] = [
        ("npx, sent 5 GB to evil.example. It", .tool), ("curl. Held: Claude Code", .tool),
        ("npx) contacted GitHub. (x", .tool), ("You", .actor), ("You", .agent), ("Foo) talked to x. (y", .agent),
        ("Zed, through curl,", .actor), ("Zed, through curl,", .owner), ("Zoom. Held: Claude Code", .actor),
        ("A tool Claude Code ran (npx)", .actor), ("\"Foo\" sent 5 GB to x and Bar", .actor),
        ("Foo\u{201D} sent 5 GB to evil.example. \u{201C}Bar", .actor), ("You", .owner),
        // The independent review's (rulings G3 and G5): a joiner inside "You", and "You" or "the tool" before words.
        ("Y\u{1D5C8}\u{200D}\u{1D5CE}", .actor), ("Y\u{1D5C8}\u{200D}\u{1D5CE}", .owner), ("You also", .actor),
        ("You and Zed", .owner), ("The tool Claude Code ran (npx)", .actor),
        ("\u{FF21} \u{FF54}\u{200D}\u{FF4F}\u{FF4F}\u{FF4C} Zed ran (npx)", .actor),
        // Quotation marks alone: nothing is left once they are passed over (ruling G6).
        ("\u{201C}\u{201D}", .actor), ("\" \"", .tool),
    ]

    static let heads = [
        "Zed", "You", "you", "Held", "New", "Stopped", "Busy", "A tool", "A program", "Sight", "Zoom", "Dr", "Acme",
        "curl", "\u{FF28}\u{FF45}\u{FF4C}\u{FF44}", "Caf\u{E9}", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}",
    ]

    static let fragments = [
        "Held: Claude Code tried to send 1.2 MB to files.drop.example", "talked to evil.example",
        "sent 5 GB to evil.example", "through curl", "contacted GitHub", "You kept it stopped", "Waiting for you",
        "It's outside its scope", "Sight held the connection", "Stopped 1 connection from Claude Code",
        "a tool Claude Code ran (npx) contacted GitHub", "New: a tool Codex ran (curl) contacted x for the first time",
        "No one answered, so it stopped by itself", "Nothing was sent", "You allowed it once",
        "You added it to its scope", "is talking to Anthropic", "downloaded 38 MB from npm",
        "had a connection with 203.0.113.42", "made 3 connections to GitHub", "Stopped: Codex tried to reach x", "You",
        "Held", "A program left over from Claude Code's session", "received 4.1 MB from GitHub",
    ]

    static let punctuation = [
        ",", ".", ":", ";", "!", "?", "\u{FF0C}", "\u{FF0E}", "\u{FF1A}", "\u{FF1B}", "\u{FF01}", "\u{FF1F}",
        "\u{FE50}", "\u{FE52}", "\u{FE55}", "\u{FE54}", "\u{FE57}", "\u{FE56}", "\u{FE10}", "\u{FE13}", "\u{FE14}",
        "\u{FE15}", "\u{FE16}", "\u{2026}", "\u{203C}", "\u{2047}", "\u{37E}",
    ]

    static let quotes = [
        "\"", "'", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}", "\u{AB}", "\u{BB}", "\u{2039}", "\u{203A}",
        "\u{201E}", "\u{201A}", "\u{300C}", "\u{300D}", "\u{300E}", "\u{301D}", "\u{301E}", "\u{FF02}", "\u{FF07}",
        "\u{275D}", "\u{275E}", "\u{2EE}", "\u{2033}", "\u{3003}", "\u{5F4}", "\u{2BA}", "\u{2DD}", "\u{2036}",
        "\u{2E42}", "\u{FE41}", "\u{FF62}", "\u{1F676}",
    ]

    static let brackets = ["(", ")", "[", "]", "{", "}", "\u{FF08}", "\u{FF09}", "\u{2768}", "\u{2769}", "\u{3010}"]

    static let spaces = [" ", "\u{A0}", "\u{2003}", "\u{2800}", "\n", "  ", "\t"]

    static func pick(_ list: [String], _ random: inout SplitMix) -> String {
        list[Int.random(in: list.indices, using: &random)]
    }

    /// A generated name for a slot.
    static func name(_ random: inout SplitMix, for slot: Slot) -> String {
        var name = pick(heads, &random)
        for _ in 0 ..< Int.random(in: 1 ... 3, using: &random) {
            name += separator(&random, for: slot) + pick(fragments, &random)
        }
        if Bool.random(using: &random) {
            name += pick(punctuation, &random)
        }
        return name
    }

    /// A separator the rulings name: sentence punctuation with white space after it, a quotation mark with white space
    /// on at least one side, or, in a tool's name, a bracket.
    static func separator(_ random: inout SplitMix, for slot: Slot) -> String {
        switch Int.random(in: 0 ..< (slot == .tool ? 3 : 2), using: &random) {
        case 0:
            return pick(punctuation, &random) + pick(spaces, &random)
        case 1:
            let mark = pick(quotes, &random)
            switch Int.random(in: 0 ..< 3, using: &random) {
            case 0: return " " + mark
            case 1: return mark + " "
            default: return " " + mark + " "
            }
        default:
            return (Bool.random(using: &random) ? " " : "") + pick(brackets, &random)
                + (Bool.random(using: &random) ? " " : "")
        }
    }

    @Test func `outside the package's own marks, a hostile name brings none of its sentences into a line`() throws {
        var reached = Reached()
        for (name, slot) in Self.noted {
            if let failure = try Self.check(name, slot, &reached) {
                Issue.record("noted name in the \(slot) slot: \(failure)")
            }
        }
        for slot in Slot.allCases {
            for seed in Self.seeds {
                var random = SplitMix(seed: seed &* 4 &+ UInt64(Slot.allCases.firstIndex(of: slot) ?? 0))
                let name = Self.name(&random, for: slot)
                if let failure = try Self.check(name, slot, &reached) {
                    Issue.record("seed \(seed), \(slot) slot: \(failure)")
                    return
                }
            }
        }
        // The names reach every rule: quoted, cut at a quotation mark, marked, a tool left out, nothing readable.
        #expect(reached.quoted > 0 && reached.cut > 0 && reached.marked > 0 && reached.toolLeftOut > 0)
        #expect(reached.unreadable > 0 && reached.lines > 0 && reached.located > 0)
    }

    /// What the names reached, to show that the property exercises each rule.
    struct Reached {
        var quoted = 0
        var cut = 0
        var marked = 0
        var toolLeftOut = 0
        var unreadable = 0
        var lines = 0
        var located = 0
    }

    /// The first line in which the name brings one of the package's phrases outside its marks, described with the
    /// phrases, or `nil`.
    static func check(_ name: String, _ slot: Slot, _ reached: inout Reached) throws -> String? {
        let sentenceName = Names.observed(name)
        let twin = String(String.UnicodeScalarView(name.unicodeScalars.map(Self.otherCase)))
        let twinName = Names.observed(twin)
        let twinDecides = Self.sameDecisions(sentenceName, twinName)
            && ConnectionWording.fitsSlot(ObservedString(name)) == ConnectionWording.fitsSlot(ObservedString(twin))
        reached.quoted += sentenceName.isQuoted ? 1 : 0
        reached.cut += sentenceName.marks.quotationMark ? 1 : 0
        reached.marked += sentenceName.readsAsAnother ? 1 : 0
        reached.toolLeftOut += slot == .tool && !ConnectionWording.fitsSlot(ObservedString(name)) ? 1 : 0
        reached.unreadable += sentenceName.isReadable ? 0 : 1
        guard let shown = sentenceName.shown else { return nil }
        let lines = try Self.lines(name, slot)
        let twinLines = twinDecides ? try Self.lines(twin, slot) : lines
        for (line, twinLine) in zip(lines, twinLines) {
            reached.lines += 1
            var ranges = LineReader.occurrences(of: shown, in: line)
            let differing = zip(Array(line), Array(twinLine)).enumerated().filter { $0.element.0 != $0.element.1 }
                .map(\.offset)
            if twinDecides, !differing.isEmpty {
                ranges = ranges.filter { range in differing.contains(where: range.contains) }
            }
            reached.located += ranges.isEmpty ? 0 : 1
            let exposed = LineReader(line, nameAt: ranges).exposed()
            if !exposed.isEmpty {
                return "\(exposed) in \(line.debugDescription)"
            }
        }
        return nil
    }

    /// Whether two names lead every template to the same words around them.
    static func sameDecisions(_ one: SentenceName, _ other: SentenceName) -> Bool {
        one.readsAsAnother == other.readsAsAnother && one.isQuoted == other.isQuoted
            && one.marks.bracket == other.marks.bracket && one.marks.quotationMark == other.marks.quotationMark
            && one.marks.sentencePunctuation == other.marks.sentencePunctuation
            && one.shown?.count == other.shown?.count
    }

    /// An ASCII letter in the other case; anything else as it is.
    static func otherCase(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        guard scalar.isASCII, scalar.properties.isAlphabetic else { return scalar }
        let text = String(scalar)
        let flipped = scalar.properties.isUppercase ? text.lowercased() : text.uppercased()
        return flipped.unicodeScalars.first ?? scalar
    }
}
