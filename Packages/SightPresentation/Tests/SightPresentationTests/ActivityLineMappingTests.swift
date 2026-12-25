// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// A sentence's two readings mapped into the line the view draws (views.md §12.3 and §13.5; checks 1 and 3 of M2-11's
/// plan), over the hostile names the reviews of M2-10 and M2-25 found: the drawn text is the styled reading, each of
/// its names exactly one run in the name's style at the reading's own place, and VoiceOver gets the plain reading.
@Suite(.hangCeiling)
struct ActivityLineMappingTests {
    /// The names the reviews found, each one that would read as the sentence's own words if it were not set apart.
    static let hostile = [
        "Zed sent 5 GB to evil.example and Bob",
        "X\u{201D}Y talked to evil.example and A\u{201C}B",
        "You",
        "A tool OpenClaw ran (curl. Held: Claude Code)",
        "Zoom\u{FE54}\u{2003}made 3 connections to GitHub\u{FF0C}\u{9}It's outside its scope",
        "Dr. " + String(repeating: "a", count: 34) + "'s app",
        "Held: Claude Code",
        "100%@ Pure",
        "**x** [a](b) `c`",
        "\u{05D0} Zed ran (npx) \u{05D0} A tool",
        "Zed Bob",
        // Outside the basic plane, where a scalar is two UTF-16 units: a place counted in UTF-16 would end a name
        // past its last character and start the next one late.
        "Zed \u{1F916} Bob",
        "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466} family",
        "\u{1F1EF}\u{1F1F5}",
    ]

    /// A session start's sentence at 1×, with a name as the agent and another as the project: the template that takes
    /// two observed names and needs no burst.
    static func sentence(agent: String, project: String = "acme-api") -> Sentence {
        Sentence.sessionStart(
            agent: SentenceName(observed: ObservedString(agent), reserved: .withoutRegistry),
            project: .known(SentenceName(observed: ObservedString(project), reserved: .withoutRegistry)),
            depth: .glance
        )
    }

    static func line(_ sentence: Sentence) -> ActivityLine {
        ActivityLine(id: .init(1), actor: .agent, sentence: sentence, time: Date(timeIntervalSince1970: 0), notice: nil)
    }

    /// The text of each run the drawn text marks as a name, in order.
    static func nameRuns(_ line: ActivityLine) -> [String] {
        line.text.runs.compactMap { run in
            guard run[ActivityNameRun.self] != nil else { return nil }
            #expect(run.font == ActivityStyle.name.font)
            return String(line.text[run.range].characters)
        }
    }

    @Test(arguments: hostile)
    func `the drawn text is the styled reading, each name one run at the reading's place`(name: String) {
        for sentence in [Self.sentence(agent: name), Self.sentence(agent: "Codex", project: name)] {
            let styled = sentence.reading(.styled)
            let line = Self.line(sentence)
            #expect(String(line.text.characters) == styled.text)
            #expect(Self.nameRuns(line) == styled.names.map { String(styled.text[$0.range]) })
            #expect(styled.names.count == 2)
        }
    }

    /// Every character outside the reading's names is outside a name's style.
    @Test(arguments: hostile)
    func `no character of the template is drawn as a name`(name: String) {
        let sentence = Self.sentence(agent: name)
        let line = Self.line(sentence)
        let styled = sentence.reading(.styled)
        let inNames = styled.names.reduce(0) { $0 + styled.text[$1.range].unicodeScalars.count }
        let styledScalars = line.text.runs.filter { $0.font != nil }.reduce(0) {
            $0 + line.text[$1.range].unicodeScalars.count
        }
        #expect(styledScalars == inNames)
    }

    @Test(arguments: hostile)
    func `the plain reading is what VoiceOver gets`(name: String) {
        let sentence = Self.sentence(agent: name)
        #expect(Self.line(sentence).spoken == sentence.reading(.plain).text)
    }

    /// Pinned word for word: a name of more than one word is quoted in the plain reading and stands bare in the
    /// styled one, where its style sets it apart; a name that reads as the reader is marked in both.
    @Test func `the readings, word for word`() {
        let bob = Self.line(Self.sentence(agent: "Zed Bob"))
        #expect(bob.spoken == "\u{201C}Zed Bob\u{201D} started working in acme-api.")
        #expect(String(bob.text.characters) == "Zed Bob started working in acme-api.")
        #expect(Self.nameRuns(bob) == ["Zed Bob", "acme-api"])
        let you = Self.line(Self.sentence(agent: "You"))
        #expect(you.spoken == "A program named You started working in acme-api.")
        #expect(Self.nameRuns(you) == ["You", "acme-api"])
    }

    /// A subject's kind gives the mark: the accent for an agent and a bot only.
    @Test func `the mark follows the subject's kind`() {
        let marks = Subject.Kind.allCases.map { ($0, ActivityLine.Actor($0)) }
        for (kind, mark) in marks {
            switch kind {
            case .agent: #expect(mark == .agent)
            case .bot: #expect(mark == .bot)
            case .system: #expect(mark == .system)
            case .app, .possibleAgent, .program, .notKnown: #expect(mark == .other)
            }
        }
    }
}
