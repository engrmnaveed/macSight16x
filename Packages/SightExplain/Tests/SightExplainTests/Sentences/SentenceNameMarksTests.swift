// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The three kinds of punctuation a name is read for (the lead's rulings N2 to N4 on M2-10), as `SentenceName` reads
/// them: sentence punctuation followed by a space or ending the name, which puts an observed name in quotation marks;
/// a quotation mark, before which every name is cut and marked as a cut name is; and a bracket. Each class is stated
/// after compatibility folding.
struct SentenceNameMarksTests {
    /// Sentence punctuation followed by a space, or ending the name, in each of the six marks and their compatibility
    /// forms, and after the cleaning that makes any run of white space one space.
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
    ]

    @Test(arguments: quoted)
    func `an observed name with sentence punctuation followed by a space or ending it is quoted`(_ text: String) {
        let name = Names.observed(text)
        #expect(name.isQuoted)
        #expect(name.marks.sentencePunctuation)
    }

    /// Punctuation inside a word, before another mark, or of a script the fold does not make into one of the six.
    static let notQuoted: [String] = [
        "python3.12", "node.js", "Mail.app", "a,b", "x:y", "Foo (Inc.)", "com.apple.WebKit.Networking", "zoom.us",
        "Visual Studio Code - Insiders", "1Password 8", "Bob's App", "Microsoft Teams (work or school)",
        // Stated limits: the ideographic full stop and the Arabic comma are not among the six or their forms.
        "Zoom\u{3002} Held Claude Code", "a\u{060C} b",
    ]

    @Test(arguments: notQuoted)
    func `a name whose punctuation is inside a word or not among the six is not quoted`(_ text: String) {
        let name = Names.observed(text)
        #expect(!name.isQuoted)
        #expect(!name.marks.sentencePunctuation)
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
        var texts = ["Foo \(mark) sent 5 GB to x", "Foo\(mark)-Bar", "Foo \(mark)"]
        // Between two letters, only an apostrophe is spared (the next test).
        if !["\u{27}", "\u{2019}", "\u{FF07}"].contains(mark) {
            texts.append("Foo\(mark)Bar")
        }
        for text in texts {
            let name = Names.observed(text)
            #expect(name.shown == "Foo\u{2026}", "\(text.unicodeScalars.map(\.value))")
            #expect(name.marks.quotationMark)
        }
        // A validated name is cut the same way: wherever a name is shown.
        #expect(Names.validated("Foo \(mark) Bar").shown == "Foo\u{2026}")
    }

    /// An apostrophe, or the right single quotation mark used as one, alone with a letter on each side, is not a
    /// quotation mark.
    static let apostrophes: [String] = [
        "Bob's App",
        "Bob\u{2019}s App",
        "Bob\u{FF07}s App",
        "Rock'n'Roll",
        "Caf\u{E9}'s",
    ]

    @Test(arguments: apostrophes)
    func `an apostrophe with a letter on each side is not a quotation mark`(_ text: String) {
        let name = Names.observed(text)
        #expect(name.shown == text || Scalars.unwrapped(name.shown ?? "") == text)
        #expect(!name.marks.quotationMark)
    }

    /// The same characters where they are not between two letters, and the left single quotation mark between two.
    static let notApostrophes: [(String, String)] = [
        ("Bob 's App", "Bob\u{2026}"), ("Bob' App", "Bob\u{2026}"), ("90's Radio", "90\u{2026}"),
        ("Bob\u{2018}s App", "Bob\u{2026}"), ("Bob's'", "Bob's\u{2026}"), ("x'\u{301}y", "x\u{2026}"),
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

    /// It reads as a name with no readable name does.
    @Test func `a name that starts with a quotation mark has nothing left to show`() {
        for text in ["\"Foo\" sent 5 GB to x and Bar", "\u{201C}New: x", "\u{AB} Agent \u{BB}", "''"] {
            let name = Names.observed(text)
            #expect(!name.isReadable)
            #expect(!name.readsAsAnother)
            #expect(name.marks.quotationMark)
        }
    }

    @Test func `the cut at a quotation mark leaves no space before its ellipsis, and the length cut still applies`() {
        #expect(Names.observed("Foo   \u{201D}").shown == "Foo\u{2026}")
        let long = String(repeating: "a", count: 50) + "\"b"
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

    /// A subject's bracket is read from its name as given, without making the name: cleaning takes out no bracket and
    /// adds none, so the two readings agree, for hostile names too.
    @Test func `a subject's name holds a bracket exactly when the name a sentence makes of it does`() throws {
        let names = HostileNameSentenceTests.names.map(\.text) + Self.brackets.map { "Foo \($0) Bar" } + Self.notQuoted
        for text in names {
            #expect(try Subjects.observed(text).nameHoldsBracket == Names.observed(text).marks.bracket)
        }
    }

    @Test func `a name with no bracket holds none, and an angle bracket is not one`() {
        for text in ["Foo Bar", "Foo < Bar >", "Foo \u{AB}Bar", "a/b", "x|y"] {
            #expect(!SentenceName.holdsBracket(text))
        }
    }
}
