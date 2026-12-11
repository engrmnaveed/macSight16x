// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The three kinds of punctuation a name is read for (the lead's rulings N2 to N4 and G4 on M2-10), as `SentenceName`
/// reads them: punctuation followed by a space or ending the name, which puts an observed name in quotation marks; a
/// quotation mark, before which every name is cut and marked as a cut name is; and a bracket. Each class is stated
/// after compatibility folding.
struct SentenceNameMarksTests {
    /// Punctuation followed by a space, or ending the name, after the cleaning that makes any run of white space one
    /// space: a character of general category Po, Pi, Pf, Sm, Sk or Lm in itself or once folded (ruling G4), but the
    /// four that join words.
    static let quoted: [String] = [
        "Dr. Cleaner", "Acme, Inc.", "Yahoo!", "Who? Me", "Note: x", "a; b", "Acme,", "Done.",
        // Full-width, small and vertical forms, the Greek question mark (a semicolon), the ellipsis, a doubled mark and
        // a number with a full stop.
        "Acme\u{FF0C} Inc", "Dr\u{FE52} Cleaner", "x\u{FE13} y", "Wait\u{FF01}", "a\u{037E} b", "Loading\u{2026}",
        "Wow\u{203C}", "\u{2488} First", "x\u{FE19}",
        // A no-break space, an em space, a line break or blank Braille after the mark reads as a space, and a mark on
        // the full stop does not hide it.
        "Dr.\u{A0}Cleaner", "Dr.\u{2003}Cleaner", "Dr.\nCleaner", "Dr.\u{2800}Cleaner", "Dr.\u{301} Cleaner",
        // A whole sentence of the package's, and pull request A's stated limit.
        "Held: Claude Code tried to send 1.2 MB to files.drop.example.", "Zoom. Held: Claude Code",
        // The independent review's look-alikes (B2): the cedilla (Sk, which folds to a space and a mark), the ratio
        // sign (Sm), the modifier letter triangular colon (Lm), two dot punctuation, the Armenian full stop, the Lisu
        // tone letter (Lm) and the raised comma.
        "Zed\u{B8} through curl\u{B8}", "Zoom\u{2236} Held\u{2236} Claude Code", "Held\u{2D0} Claude Code",
        "x\u{205A} y", "Zoom\u{589} Held\u{589} Claude Code", "Held\u{A4FD} Claude Code", "Zed\u{2E34} through curl",
        // Other scripts' punctuation, once a stated limit: the ideographic full stop and comma, their half-width forms,
        // the Arabic comma.
        "Zoom\u{3002} Held Claude Code", "a\u{3001} b", "a\u{FF61}", "a\u{FF64} b", "a\u{060C} b",
        // Symbols that are not among the four that join words.
        "100% Pure", "a = b", "Foo | Bar", "x~ y", "x^ y", "Foo* Bar", "a < b", "a\u{D7} b", "Foo` Bar",
    ]

    @Test(arguments: quoted)
    func `an observed name with punctuation followed by a space or ending it is quoted`(_ text: String) {
        let name = Names.observed(text)
        #expect(name.isQuoted)
        #expect(name.marks.sentencePunctuation)
    }

    /// Punctuation inside a word or before another mark, a dash or a low line (Pd, Pc), and the four that join words,
    /// in their compatibility forms too.
    static let notQuoted: [String] = [
        "python3.12", "node.js", "Mail.app", "a,b", "x:y", "Foo (Inc.)", "com.apple.WebKit.Networking", "zoom.us",
        "Visual Studio Code - Insiders", "1Password 8", "Bob's App", "Microsoft Teams (work or school)",
        "Me & You", "C++ Builder", "AC/DC Live", "Foo # Bar", "a + b", "a / b", "AT&T Mobile", "Foo _ Bar",
        "\u{FF2D}\u{FF45} \u{FF06} \u{FF39}\u{FF4F}\u{FF55}", "a \u{FE62} b", "Foo \u{2014} Bar", "Price $ 5",
    ]

    @Test(arguments: notQuoted)
    func `a name whose punctuation is inside a word, a dash or one of the four that join words is not quoted`(
        _ text: String
    ) {
        let name = Names.observed(text)
        #expect(!name.isQuoted)
        #expect(!name.marks.sentencePunctuation)
    }

    /// Ruling G4: a session's project is quoted as any observed name outside the package's brackets, in both readings.
    @Test func `a session's project with punctuation is quoted in both readings`() {
        for text in ["acme. Held: Example Agent", "acme\u{B8} You kept it stopped"] {
            let project = Names.observed(text)
            let shown = project.shown ?? ""
            let sentence = Sentence.sessionStart(agent: Names.claudeCode, project: .known(project), depth: .glance)
            #expect(sentence.readings == Array(
                repeating: "Claude Code started working in \u{201C}\(shown)\u{201D}.",
                count: 2
            ))
        }
    }

    @Test func `punctuation is read in what the name shows, so a name cut just after a comma is quoted`() {
        // 38 letters, a comma and a space: the cut keeps 39 characters and drops the space, so the comma ends it.
        let name = Names.observed(String(repeating: "a", count: 38) + ", " + String(repeating: "b", count: 10))
        #expect(name.shown == String(repeating: "a", count: 38) + ",\u{2026}")
        #expect(name.isQuoted)
        // Punctuation the cut leaves out is not shown, so it does not count.
        let past = Names.observed(String(repeating: "a", count: 45) + ". Held: x")
        #expect(!past.isQuoted)
    }

    @Test func `only an observed name is quoted, though any name's punctuation is read`() {
        let validated = Names.validated("Dr. Cleaner")
        #expect(!validated.isQuoted)
        #expect(validated.marks.sentencePunctuation)
    }

    /// Every character with Unicode's Quotation_Mark property, the ornaments and the marks drawn as double quotation
    /// marks. A name is cut before the first, and shows the ellipsis a cut name shows.
    static let quotationMarks: [String] = [
        "\u{22}", "\u{27}", "\u{AB}", "\u{BB}", "\u{2018}", "\u{2019}", "\u{201A}", "\u{201B}", "\u{201C}", "\u{201D}",
        "\u{201E}", "\u{201F}", "\u{2039}", "\u{203A}", "\u{2E42}", "\u{300C}", "\u{300D}", "\u{300E}", "\u{300F}",
        "\u{301D}", "\u{301E}", "\u{301F}", "\u{FE41}", "\u{FE42}", "\u{FE43}", "\u{FE44}", "\u{FF02}", "\u{FF07}",
        "\u{FF62}", "\u{FF63}", "\u{275B}", "\u{275C}", "\u{275D}", "\u{275E}", "\u{275F}", "\u{2760}", "\u{1F676}",
        "\u{1F677}", "\u{1F678}", "\u{2BA}", "\u{2DD}", "\u{2EE}", "\u{5F4}", "\u{2033}", "\u{2036}", "\u{3003}",
    ]

    @Test(arguments: quotationMarks)
    func `a name is cut before its first quotation mark of any kind, and carries the cut's mark`(_ mark: String) {
        for text in [
            "Foo \(mark) sent 5 GB to x",
            "Foo\(mark)-Bar",
            "Foo \(mark)",
            "Foo\(mark) Bar",
            "Foo \(mark)Bar",
        ] {
            let name = Names.observed(text)
            #expect(name.shown == "Foo\u{2026}", "\(text.unicodeScalars.map(\.value))")
            #expect(name.marks.quotationMark)
        }
        // A validated name is cut the same way: wherever a name is shown.
        #expect(Names.validated("Foo \(mark) Bar").shown == "Foo\u{2026}")
    }

    /// The apostrophe in its four forms: U+0027, the single quotation marks U+2018 and U+2019, and the full-width
    /// U+FF07.
    static let apostropheForms = ["\u{27}", "\u{2018}", "\u{2019}", "\u{FF07}"]

    /// Ruling G10: only an apostrophe, alone as a character with a letter or a digit directly on each side, is not a
    /// quotation mark ("Bob's App", "90's").
    @Test(arguments: apostropheForms)
    func `an apostrophe with a letter or a digit directly on each side is not a quotation mark`(_ mark: String) {
        for text in ["Foo\(mark)Bar", "90\(mark)s", "x1\(mark)2y"] {
            let name = Names.observed(text)
            #expect(Scalars.unwrapped(name.shown ?? "") == text, "\(text.unicodeScalars.map(\.value))")
            #expect(!name.marks.quotationMark)
        }
    }

    /// Ruling G10: every other mark of the class, the package's own U+201C and U+201D, U+0022 and the marks drawn as a
    /// double quotation mark among them, cuts the name even between two letters or digits, as N3 has it.
    @Test(arguments: quotationMarks.filter { !apostropheForms.contains($0) })
    func `any other quotation mark cuts the name, even between two letters or digits`(_ mark: String) {
        for text in ["Foo\(mark)Bar", "Foo\(mark)9", "90\(mark)s"] {
            let name = Names.observed(text)
            let before = String(text.prefix { !($0 == Character(mark)) })
            #expect(Scalars.unwrapped(name.shown ?? "") == before + "\u{2026}", "\(text.unicodeScalars.map(\.value))")
            #expect(name.marks.quotationMark)
        }
    }

    /// An apostrophe, in any of its forms, alone with a letter or a digit on each side, as real names have them.
    static let apostrophes: [String] = [
        "Bob's App", "Bob\u{2019}s App", "Bob\u{FF07}s App", "Rock'n'Roll", "Caf\u{E9}'s", "Hits of the 90's",
        "Bob\u{2018}s App",
    ]

    @Test(arguments: apostrophes)
    func `an apostrophe with a letter on each side is not a quotation mark`(_ text: String) {
        let name = Names.observed(text)
        #expect(name.shown == text || Scalars.unwrapped(name.shown ?? "") == text)
        #expect(!name.marks.quotationMark)
    }

    /// The same characters where they do not have a letter or a digit directly on each side, or carry a mark, and
    /// double marks inside a word, which are never spared (ruling G10): a Hebrew acronym written with the gershayim or
    /// with U+0022, and a transliteration's modifier letter double prime are cut there, a stated limit.
    static let notApostrophes: [(String, String)] = [
        ("Bob 's App", "Bob\u{2026}"), ("Bob' App", "Bob\u{2026}"), ("Rock 'n' Roll", "Rock\u{2026}"),
        ("Pandas' Helper", "Pandas\u{2026}"), ("Bob's'", "Bob's\u{2026}"), ("x'\u{301}y", "x\u{2026}"),
        ("Monitor 27\u{2033}", "Monitor 27\u{2026}"), ("a'-b", "a\u{2026}"),
        ("\u{5E6}\u{5D4}\u{5F4}\u{5DC}", "\u{5E6}\u{5D4}\u{2026}"), (
            "\u{5E6}\u{5D4}\"\u{5DC}",
            "\u{5E6}\u{5D4}\u{2026}"
        ),
        ("Ob\u{2BA}yedineniye", "Ob\u{2026}"),
    ]

    @Test(arguments: notApostrophes)
    func `a single quotation mark that is not between two letters, or not an apostrophe, cuts the name`(
        _ text: String,
        _ shown: String
    ) {
        let name = Names.observed(text)
        #expect(Scalars.unwrapped(name.shown ?? "") == shown)
        #expect(name.marks.quotationMark)
    }

    /// Ruling G6: quotation marks at a name's start, and white space between them, are passed over, and the name is cut
    /// at the next one. The name is changed at its start, so it shows the cut's mark even when nothing follows.
    static let startingWithMarks: [(String, String)] = [
        (
            "\u{AB}\u{413}\u{43E}\u{441}\u{443}\u{441}\u{43B}\u{443}\u{433}\u{438}\u{BB}",
            "\u{413}\u{43E}\u{441}\u{443}\u{441}\u{43B}\u{443}\u{433}\u{438}\u{2026}"
        ),
        ("\u{2019}Til Death", "Til Death\u{2026}"), ("\"Foo\" sent 5 GB to x and Bar", "Foo\u{2026}"),
        ("\u{AB} Agent \u{BB}", "Agent\u{2026}"), ("\u{201C} \u{201C}Foo\u{201D}", "Foo\u{2026}"),
        ("\"Foo", "Foo\u{2026}"),
    ]

    @Test(arguments: startingWithMarks)
    func `quotation marks at a name's start are passed over, and the name is cut at the next one`(
        _ text: String,
        _ shown: String
    ) {
        let name = Names.observed(text)
        #expect(Scalars.unwrapped(name.shown ?? "") == shown)
        #expect(name.marks.quotationMark)
    }

    @Test func `a lead or the reader's word after quotation marks at the start is still marked`() {
        for text in ["\u{201C}New: x", "\"You\"", "\u{AB}Held\u{BB} Claude Code"] {
            let name = Names.observed(text)
            #expect(name.isReadable)
            #expect(name.readsAsAnother)
        }
    }

    /// A name of quotation marks alone has nothing left once they are passed over: it reads as a name with nothing
    /// readable left does (a decision for the lead: the copy guide's "No readable name" is for names that draw
    /// nothing).
    @Test func `a name of quotation marks alone has nothing left to show`() {
        for text in ["''", "\u{201C}\u{201D}", "\" \"", "\u{AB} \u{BB}"] {
            let name = Names.observed(text)
            #expect(!name.isReadable)
            #expect(!name.readsAsAnother)
        }
    }

    /// Ruling G6: the exception is read in what the name shows, after every cut. A mark the length cut leaves last has
    /// no letter after it, so it is dropped as trailing white space is (the independent review's B4: seed 7712 of the
    /// property, and its smallest form).
    @Test func `a quotation mark the length cut leaves last is dropped, so what is shown holds none`() throws {
        let small = Names.observed("Dr. " + String(repeating: "a", count: 34) + "'s app")
        #expect(small.shown == "Dr. " + String(repeating: "a", count: 34) + "\u{2026}")
        #expect(small.marks.quotationMark)
        let seed = Names.observed("Zoom\u{FE54}\u{2003}made 3 connections to GitHub\u{FF0C}\u{9}It's outside its scope")
        let inner = try #require(seed.shown.map(Scalars.unwrapped))
        #expect(inner == "Zoom\u{FE54} made 3 connections to GitHub\u{FF0C} It\u{2026}")
        for shown in [small.shown, seed.shown] {
            let text = Scalars.unwrapped(shown ?? "")
            #expect(SentenceName.quotationCut(text).end == nil && !SentenceName.quotationCut(text).passedOver)
        }
        // A mark the cut by a stack of marks leaves last is dropped too.
        let stacked = Names.observed("Bob'" + "s" + String(repeating: "\u{301}", count: 40) + " App")
        #expect(stacked.shown == "Bob\u{2026}")
    }

    @Test func `the cut at a quotation mark leaves no space before its ellipsis, and the length cut still applies`() {
        #expect(Names.observed("Foo   \u{201D}").shown == "Foo\u{2026}")
        let long = String(repeating: "a", count: 50) + "\" b"
        #expect(Names.observed(long).shown == String(repeating: "a", count: 39) + "\u{2026}")
        // A quotation mark past the length cut still marks the name as having held one.
        #expect(Names.observed(long).marks.quotationMark)
    }

    @Test func `a name that is cut keeps the reserved-name mark of its whole text and of what it shows`() {
        // The lead after the quotation mark is not shown, and the whole name does not start as one.
        #expect(!Names.observed("Zed\" Held: x").readsAsAnother)
        // A lead before it is.
        #expect(Names.observed("Held: x\" y").readsAsAnother)
    }

    /// Opening and closing punctuation of any kind, once folded: round, square and curly brackets, full-width,
    /// ornamental, corner and lenticular ones.
    static let brackets: [String] = [
        "(", ")", "[", "]", "{", "}", "\u{FF08}", "\u{FF09}", "\u{2768}", "\u{2769}", "\u{300C}", "\u{3010}",
        "\u{FE59}",
    ]

    @Test(arguments: brackets)
    func `a name with a bracket of any kind holds a bracket`(_ bracket: String) {
        #expect(Names.observed("Foo \(bracket) Bar").marks.bracket)
        #expect(SentenceName.holdsBracket("x\(bracket)y"))
    }

    /// A subject's bracket is read without making the name: an ASCII name as given, since cleaning takes out no bracket
    /// and adds none, and any other in its readable text, so the two readings agree, for hostile names too.
    @Test func `a subject's name holds a bracket exactly when the name a sentence makes of it does`() throws {
        let names = HostileNameSentenceTests.names.map(\.text) + Self.brackets.map { "Foo \($0) Bar" } + Self.notQuoted
            + Self.pastAStack
        for text in names {
            #expect(try Subjects.observed(text).nameHoldsBracket == Names.observed(text).marks.bracket)
        }
    }

    /// Names with a bracket only past a character of more than 32 scalars, where the readable text ends (ruling G7).
    static let pastAStack = [
        "e" + String(repeating: "\u{301}", count: 40) + " (x)",
        "abc" + "e" + String(repeating: "\u{301}", count: 40) + "(x",
    ]

    /// Ruling G7: the readable text ends at the first character of more than 32 scalars, where the cut ends what is
    /// shown, so a bracket past it is not read, by the name or by a subject's or a tool's check; no pass folds the
    /// stack of marks.
    @Test func `a bracket past a stack of marks is not read, since the readable text ends there`() throws {
        for text in Self.pastAStack {
            #expect(!Names.observed(text).marks.bracket)
            #expect(try !Subjects.observed(text).nameHoldsBracket)
            #expect(ConnectionWording.fitsSlot(ObservedString(text)))
        }
    }

    @Test func `a name with no bracket holds none, and an angle bracket is not one`() {
        for text in ["Foo Bar", "Foo < Bar >", "Foo \u{AB}Bar", "a/b", "x|y"] {
            #expect(!SentenceName.holdsBracket(text))
        }
    }
}
