// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The lead's rulings N6 and G8 on M2-10: over generated hostile names, outside the package's quotation marks and
/// brackets, a line holds no sentence opener, verb phrase or answer of the package's other than the template's own; and
/// a line's name spans cover exactly its names.
///
/// **The properties, exactly.** For every name below, in every slot it is put in (the actor of every connection form,
/// of pull request A's three sentences and of pull request E's: the read, the exposure, each permission pattern, the
/// session start and summary from their inputs, and the status sentences that name an actor; the agent inside "a tool …
/// ran (…)" and "a program left over from …'s session" and "a program from …'s session", in a connection's line, a
/// read and an inherited access; the tool, in brackets and beside "through", and the app an access is inherited
/// through; the scope's owner), at every depth:
/// - **The plain reading** (rulings G2 to G6), for names with any separator at all: no occurrence in the line of one of
///   `LineReader`'s phrases, of one of its openers at a sentence's start, or of one of its phrase starts at a
///   sentence's start, holds a character of the name's text that no pair of the package's own marks encloses, and no
///   white space of the name's text stands outside such a pair (`LineReader` says how marks are paired).
/// - **The styled reading** (rulings G3 to G6, the second line): the same but the white space, for names whose
///   separators are those the character rules handle: punctuation of G4's class with white space after it, a
///   quotation mark of N3's class with white space on at least one side, or, for a tool only, a bracket.
/// - **The spans** (ruling G1), in both readings and for every name: every character of the name's text in the line
///   stands inside a name span, every span that holds one covers exactly the name's shown text and is of the observed
///   origin, no span is of the system's origin, and the spans are in order, apart, and on character boundaries.
/// - **The system's own name** (M2-11, `NameRulePropertyTests+System.swift`): wherever a sentence names the system it
///   has one span of the system's origin over "macOS", the plain and the styled reading are the same text, and a
///   program that calls itself "macOS" reads otherwise in both readings, its span observed.
///
/// The name's text is found where it stands by rendering the line again with the name's ASCII letters in the other
/// case, which changes no decision: the characters that differ are the name's, and a template word that happens to read
/// as the name ("You", "Held:") is not taken for it. The reader folds and pairs on its own (`LineReader`), apart from
/// the code's predicates: its own fold, joiners taken out; its own list of quotation marks; its own reading of the
/// exception, which spares an apostrophe between two letters or digits and no other mark (ruling G10).
///
/// **The names.** The names the reviews found (`noted`), and names generated from a seed: a head (a lead word, "You",
/// "A tool", "The tool", "Sight", plain names, full-width, mathematical and right-to-left ones, some with a joiner
/// inside), then one to three of the package's phrases or whole sentences, each after a separator, and sometimes
/// punctuation ending the name. For the plain reading the separators include those no character rule handles: white
/// space alone, nothing at all, punctuation with no space after it, a zero-width space, a combining mark on a space,
/// look-alike quotation marks outside N3's class, and the four characters G4 spares (&, +, /, #).
///
/// **What it cannot see.** A phrase that is not in `LineReader`'s lists, which it matches as words and without grammar
/// (a synonym or an inflection: "uploaded", "Approved by you"); look-alike letters from another script, which its fold
/// does not make Latin; a quotation mark look-alike outside N3's class, which neither it nor the code takes for a mark
/// (U+2034, U+02F6, U+02BC), and which may still pair, to a person's eye, with the package's own marks in the plain
/// reading; text drawn right
/// to left, which it reads in logical order; a name of one word, which the plain reading does not quote and which the
/// generator never makes of a phrase; anything inside the package's own brackets (the tool in "(…)"), which the rulings
/// allow; in the styled reading, a phrase joined to a name by a separator no character rule handles, which only the
/// view's style sets apart; names in slots other than these four (a session's project, a service, a host); and forms it
/// does not render.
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

    /// Which separators a generated name is made with.
    enum Separators {
        /// Those the character rules handle (rulings G4, N3 and N4).
        case ruled
        /// Those, and those no character rule handles, which only the plain reading's quotation marks keep apart.
        case any
    }

    /// The names the reviews found, each in the slot it was found in.
    static let noted: [(String, Slot)] = [
        ("npx, sent 5 GB to evil.example. It", .tool), ("curl. Held: Claude Code", .tool),
        ("npx) contacted GitHub. (x", .tool), ("You", .actor), ("You", .agent), ("Foo) talked to x. (y", .agent),
        ("Zed, through curl,", .actor), ("Zed, through curl,", .owner), ("Zoom. Held: Claude Code", .actor),
        ("A tool Claude Code ran (npx)", .actor), ("\"Foo\" sent 5 GB to x and Bar", .actor),
        ("Foo\u{201D} sent 5 GB to evil.example. \u{201C}Bar", .actor), ("You", .owner),
        // The independent review's (rulings G3 to G6): a joiner inside "You" and "a tool", "You" or "the tool" before
        // words, the punctuation look-alikes, a mark on a space, and the seed whose cut left a quotation mark.
        ("Y\u{1D5C8}\u{200D}\u{1D5CE}", .actor), ("Y\u{1D5C8}\u{200D}\u{1D5CE}", .owner), ("You also", .actor),
        ("You and Zed", .owner), ("The tool Claude Code ran (npx)", .actor),
        ("\u{FF21} \u{FF54}\u{200D}\u{FF4F}\u{FF4F}\u{FF4C} Zed ran (npx)", .actor),
        ("Zed\u{B8} through curl\u{B8}", .actor), ("Zed\u{B8} through curl\u{B8}", .owner),
        ("Zoom\u{2236} Held\u{2236} Claude Code", .actor), ("Held\u{2D0} Claude Code", .actor),
        ("Foo \u{30E} sent 5 GB to evil.example. \u{30E} Bar", .actor),
        ("Dr. " + String(repeating: "a", count: 34) + "'s app", .actor),
        // The name the review's seed 7712 gave, before this round changed the generator's lists.
        ("Zoom\u{FE54}\u{2003}made 3 connections to GitHub\u{FF0C}\u{9}It's outside its scope", .owner),
        ("Zoom\u{FE54}\u{2003}made 3 connections to GitHub\u{FF0C}\u{9}It's outside its scope", .actor),
        // Double marks between two letters, which would close the package's marks from inside: never spared (G10).
        ("X\u{201D}Y talked to evil.example and A\u{201C}B", .actor), ("X\"Y talked to evil.example and A\"B", .owner),
        ("X\u{5F4}Y talked to evil.example and A\u{5F4}B", .tool),
        // Quotation marks alone: nothing is left once they are passed over (ruling G6).
        ("\u{201C}\u{201D}", .actor), ("\" \"", .tool),
        // A program that calls itself by the system's name: marked, and its span observed, never the system's (M2-11).
        ("macOS", .actor), ("macOS", .agent), ("macOS", .tool), ("macOS", .owner),
        // A program of the person's that says in its name that it is another account's (`decisions.md` #62 a).
        ("Zed, in another account on this Mac,", .actor), ("curl, in another account on this Mac,", .tool),
    ]

    /// Names that only the plain reading keeps apart: a phrase joined by white space alone (ruling G2).
    static let notedForPlainText: [(String, Slot)] = [
        ("Zed sent 5 GB to evil.example and Bob", .actor), ("Zed sent 5 GB to evil.example and Bob", .owner),
        ("curl and Claude Code", .tool), ("Foo (sent 5 GB to evil.example) Bar", .actor),
        ("x) talked to evil.example (y", .agent), ("Zed,talked to evil.example", .actor),
        ("\u{2068}Zoom\u{3002} You kept it stopped", .actor), ("Zed in another account on this Mac", .actor),
    ]

    @Test func `in the plain reading a hostile name, of any separators, brings none of the package's sentences`(
    ) throws {
        var reached = Reached()
        for (name, slot) in Self.noted + Self.notedForPlainText {
            if let failure = try Self.check(name, slot, .plain, &reached) {
                Issue.record("noted name in the \(slot) slot: \(failure)")
            }
        }
        try Self.generated(.any, .plain, &reached)
        // The names reach every rule: quoted, cut at a quotation mark, marked, a tool left out, nothing readable.
        #expect(reached.quoted > 0 && reached.cut > 0 && reached.marked > 0 && reached.toolLeftOut > 0)
        #expect(reached.unreadable > 0 && reached.lines > 0 && reached.located > 0 && reached.spans > 0)
    }

    @Test func `in the styled reading the character rules keep a hostile name's sentences out of a line`() throws {
        var reached = Reached()
        for (name, slot) in Self.noted {
            if let failure = try Self.check(name, slot, .styled, &reached) {
                Issue.record("noted name in the \(slot) slot: \(failure)")
            }
        }
        try Self.generated(.ruled, .styled, &reached)
        #expect(reached.quoted > 0 && reached.cut > 0 && reached.marked > 0 && reached.toolLeftOut > 0)
        #expect(reached.lines > 0 && reached.located > 0 && reached.spans > 0)
    }

    /// Checks the names generated from every seed, in every slot, and records the first that fails in each slot.
    static func generated(_ separators: Separators, _ kind: SentenceReading.Kind, _ reached: inout Reached) throws {
        for slot in Slot.allCases {
            for seed in seeds {
                var random = SplitMix(seed: seed &* 4 &+ UInt64(Slot.allCases.firstIndex(of: slot) ?? 0))
                let name = name(&random, for: slot, separators)
                if let failure = try check(name, slot, kind, &reached) {
                    Issue.record("seed \(seed), \(slot) slot: \(failure)")
                    break
                }
            }
        }
    }

    /// What the names reached, to show that the properties exercise each rule.
    struct Reached {
        var quoted = 0
        var cut = 0
        var marked = 0
        var toolLeftOut = 0
        var unreadable = 0
        var lines = 0
        var located = 0
        var spans = 0
    }

    /// The first line in which the name brings one of the package's phrases outside its marks, leaves a space of its
    /// own outside them in the plain reading, or stands outside its spans, described, or `nil`.
    static func check(_ name: String, _ slot: Slot, _ kind: SentenceReading.Kind, _ reached: inout Reached)
        throws -> String?
    {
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
        let sentences = try Self.sentences(name, slot)
        let twins = twinDecides ? try Self.sentences(twin, slot) : sentences
        for (sentence, twinSentence) in zip(sentences, twins) {
            reached.lines += 1
            let reading = sentence.reading(kind)
            let line = reading.text
            var ranges = LineReader.occurrences(of: shown, in: line)
            let differing = zip(Array(line), Array(twinSentence.reading(kind).text)).enumerated()
                .filter { $0.element.0 != $0.element.1 }.map(\.offset)
            if twinDecides, !differing.isEmpty {
                ranges = ranges.filter { range in differing.contains(where: range.contains) }
            }
            reached.located += ranges.isEmpty ? 0 : 1
            let reader = LineReader(line, nameAt: ranges)
            var exposed = reader.exposed()
            if kind == .plain, reader.exposesWhiteSpace() {
                exposed.append("a space of the name")
            }
            if !exposed.isEmpty {
                return "\(exposed) in \(line.debugDescription)"
            }
            if let failure = Self.checkSpans(reading, shown: shown, nameAt: twinDecides ? differing : []) {
                return "\(failure) in \(line.debugDescription)"
            }
            reached.spans += reading.names.isEmpty ? 0 : 1
        }
        return nil
    }

    /// Ruling G1, read in a line: every character of the name (where its twin differs) is inside a span, a span that
    /// holds one covers exactly the name's shown text, and the spans are in order, apart and on character boundaries.
    static func checkSpans(_ reading: SentenceReading, shown: String, nameAt offsets: [Int]) -> String? {
        let text = reading.text
        var previous = text.startIndex
        var covered: [Range<Int>] = []
        for span in reading.names {
            guard span.range.lowerBound >= previous,
                  span.range.lowerBound.samePosition(in: text) != nil,
                  span.range.upperBound.samePosition(in: text) != nil
            else { return "spans out of order or off a character boundary" }
            previous = span.range.upperBound
            let start = text.distance(from: text.startIndex, to: span.range.lowerBound)
            let range = start ..< start + text[span.range].count
            if offsets.contains(where: range.contains), String(text[span.range]) != shown {
                return "a span that does not cover exactly the name (\(span.slot))"
            }
            // The names here are observed, and the lines name no system: a span that holds the name says it was
            // observed, and no span says it is the system's own word (M2-11).
            if offsets.contains(where: range.contains), span.origin != .observed {
                return "a span over the name of origin \(span.origin) (\(span.slot))"
            }
            if span.origin == .system {
                return "a span of the system's origin in a line that does not name the system"
            }
            covered.append(range)
        }
        if let outside = offsets.first(where: { offset in !covered.contains { $0.contains(offset) } }) {
            return "a character of the name outside every span, at \(outside)"
        }
        return nil
    }

    /// Whether two names lead every template to the same words around them.
    static func sameDecisions(_ one: SentenceName, _ other: SentenceName) -> Bool {
        one.readsAsAnother == other.readsAsAnother && one.isQuoted == other.isQuoted
            && one.isQuotedInPlainText == other.isQuotedInPlainText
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
