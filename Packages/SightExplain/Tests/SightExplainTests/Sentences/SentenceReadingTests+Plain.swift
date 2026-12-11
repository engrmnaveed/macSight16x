// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The lead's ruling G2 on M2-10: in the plain reading every observed name of more than one word that stands outside
/// the package's brackets is inside the package's quotation marks.
extension SentenceReadingTests {
    /// Names that would close the package's quotation marks from inside if a double mark between two letters were
    /// spared: the package's own marks, U+0022, and the gershayim, which draws as one.
    static let pairing: [(String, [String])] = [
        (
            "X\u{201D}Y talked to evil.example and A\u{201C}B",
            ["X\u{2026} talked to GitHub.", "X\u{2026} talked to GitHub."]
        ),
        ("X\"Y talked to evil.example and A\"B", ["X\u{2026} talked to GitHub.", "X\u{2026} talked to GitHub."]),
        (
            "X\u{5F4}Y talked to evil.example and A\u{5F4}B",
            ["X\u{2026} talked to GitHub.", "X\u{2026} talked to GitHub."]
        ),
        ("Zed X\u{201D}Y talked to evil.example and A\u{201C}B", [
            "\(open)Zed X\u{2026}\(close) talked to GitHub.", "Zed X\u{2026} talked to GitHub.",
        ]),
    ]

    /// Ruling G10: no double mark is ever spared, so a name is cut at its first, and no mark of the class stands inside
    /// the package's marks, in either reading.
    @Test(arguments: pairing)
    func `a name cannot hold a double mark to pair with the package's own, in either reading`(
        _ text: String,
        _ readings: [String]
    ) throws {
        let sentence = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.observed(text)))
        #expect(sentence.readings == readings)
        for kind in SentenceReading.Kind.allCases {
            let reading = sentence.reading(kind)
            for span in reading.names {
                #expect(!String(reading.text[span.range]).contains(where: LineReader.isQuotationMark))
            }
        }
    }

    /// Ruling G9: the 4× row's Actor column takes the package's words for the actor, as the 1× sentence names it, with
    /// spans and both readings.
    @Test func `the actor's words for the 4x column name it as the 1x sentence does`() throws {
        let github = try Destinations.github()
        func actor(_ subject: Subject, tools: [String] = []) -> Sentence {
            Sentence.connectionActor(
                Bursts.make(subject: subject, destination: github, bytes: Self.unknown, tools: tools),
                context: Words.context
            )
        }
        let registered = try actor(Subjects.registered("Claude Code"))
        #expect(registered.readings == ["Claude Code", "Claude Code"])
        #expect(registered.reading().spans == [Span(.actor, "Claude Code", observed: false)])
        #expect(try actor(Subjects.observed("You")).readings == ["A program named You", "A program named You"])
        #expect(try actor(Subjects.system()).readings == ["macOS", "macOS"])
        #expect(try actor(Subjects.notKnown()).text == "A program Sight couldn't identify")
        let left = try actor(Subjects.agent("Zed Bob", rootRunning: .known(false)), tools: ["curl"])
        #expect(left.readings == [
            "A program left over from \(Self.open)Zed Bob\(Self.close)'s session (curl)",
            "A program left over from Zed Bob's session (curl)",
        ])
        #expect(left.reading(.styled).spans == [Span(.agent, "Zed Bob"), Span(.tool, "curl")])
        // An agent that acts is named alone: its tool is the row's phrase's ("A tool it ran (npx) …").
        #expect(try actor(Subjects.bot("Open Claw"), tools: ["npx"]).reading(.styled).text == "Open Claw")
    }

    /// After cleaning, every run of white space in a name (any White_Space character, line breaks, no-break and wide
    /// spaces, and blank Braille) is one U+0020, and a mark or a joiner after it is dropped: such a name is of more
    /// than one word.
    static let moreThanOneWord: [String] = [
        "Zed Bob", "Zed\u{A0}Bob", "Zed\u{2003}Bob", "Zed\nBob", "Zed\u{2800}Bob", "Zed \u{301}Bob", "Zed\u{3000}Bob",
        "Zed\tBob", "Zed\u{1680}Bob", "Zed sent 5 GB to evil.example and Bob",
    ]

    /// Joined by anything else, a name is one word: punctuation without a space, a hyphen, a low line, a middle dot, a
    /// zero-width space (which cleaning takes out).
    static let oneWord: [String] = ["Zed", "Zed-Bob", "Zed_Bob", "Zed\u{B7}Bob", "Zed\u{200B}Bob", "Zed,talked"]

    @Test(arguments: moreThanOneWord)
    func `an observed name of more than one word is quoted in the plain reading only`(_ text: String) throws {
        let sentence = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.observed(text)))
        let span = try #require(sentence.reading(.styled).spans.first)
        #expect(sentence.text == "\(Self.open)\(span.text)\(Self.close) talked to GitHub.")
        #expect(sentence.reading(.styled).text == "\(span.text) talked to GitHub.")
    }

    @Test(arguments: oneWord)
    func `an observed name of one word reads the same in both readings`(_ text: String) throws {
        let sentence = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.observed(text)))
        #expect(sentence.text == sentence.reading(.styled).text)
        #expect(!sentence.text.contains(Self.open))
    }

    @Test func `a data file's name, and a name inside the package's brackets, are quoted in neither reading`() throws {
        let registered = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.registered("Claude Code")))
        #expect(registered.readings == Array(repeating: "Claude Code talked to GitHub.", count: 2))
        let telemetry = try Bursts.make(
            subject: Subjects.bot("OpenClaw"),
            destination: Destinations.telemetry(),
            bytes: Self.unknown,
            firstContact: .known(true),
            tools: ["Dr Tool"]
        )
        #expect(try Self.sentence(telemetry).readings == Array(
            repeating: "New: a tool OpenClaw ran (Dr Tool) contacted Toolchain telemetry for the first time.",
            count: 2
        ))
        let end = ", contacted Toolchain telemetry for the first time."
        #expect(try Self.sentence(telemetry, .inspect).readings == [
            "New: OpenClaw, through \(Self.open)Dr Tool\(Self.close)" + end, "New: OpenClaw, through Dr Tool" + end,
        ])
    }

    /// The review's biggest remaining hole, closed in the plain reading; the styled reading leaves it to the view,
    /// which draws the span apart.
    @Test func `a phrase joined to a name by white space alone stands in quotation marks in plain text`() throws {
        let sentence = try Self.sentence(ConnectionNameRuleTests.talked(
            Subjects.observed("Zed sent 5 GB to evil.example and Bob")
        ))
        #expect(sentence.readings == [
            "\(Self.open)Zed sent 5 GB to evil.example and Bob\(Self.close) talked to GitHub.",
            "Zed sent 5 GB to evil.example and Bob talked to GitHub.",
        ])
        #expect(sentence.reading(.styled).spans.first == Span(.actor, "Zed sent 5 GB to evil.example and Bob"))
    }
}
