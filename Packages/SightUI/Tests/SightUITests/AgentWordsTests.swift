// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// A cell's words (views.md §14.4, rule 2 of the plan's §4): each name the sentence gives a place for is exactly one
/// run in the name's style for the cell's type, no other character is in one, the text is shown as it is and never
/// read as Markdown or a localized key, and VoiceOver gets the plain reading.
struct AgentWordsTests {
    /// A name's run in a drawn cell: its place among the names, its scalars, and whether it is in the name's font.
    struct Run: Equatable {
        let place: Int
        let scalars: Range<Int>
        let isNameStyle: Bool
    }

    static func nameRuns(_ text: AttributedString, style: AgentWords.Style) -> [Run] {
        let scalars = text.unicodeScalars
        return text.runs.compactMap { run in
            guard let place = run[ActivityNameRun.self] else { return nil }
            return Run(
                place: place,
                scalars: scalars.distance(from: scalars.startIndex, to: run.range.lowerBound)
                    ..< scalars.distance(from: scalars.startIndex, to: run.range.upperBound),
                isNameStyle: run.font == AgentWords.nameFont(style)
            )
        }
    }

    /// The scalar offsets of every run that has a font of its own, marked as a name or not.
    static func styledScalars(_ text: AttributedString) -> [Int] {
        let scalars = text.unicodeScalars
        return text.runs.flatMap { run -> [Int] in
            guard run.font != nil else { return [] }
            let lower = scalars.distance(from: scalars.startIndex, to: run.range.lowerBound)
            let upper = scalars.distance(from: scalars.startIndex, to: run.range.upperBound)
            return Array(lower ..< upper)
        }
    }

    /// A cell made of parts, the names' places worked out from the parts as a reading gives them.
    enum Part {
        case words(String)
        case name(String)
    }

    /// A cell and what it was made from.
    struct Made {
        let words: AgentWords
        let text: String
        let names: [Range<Int>]
    }

    static func words(_ parts: [Part]) -> Made {
        var text = ""
        var names: [Range<Int>] = []
        for part in parts {
            switch part {
            case let .words(words):
                text += words
            case let .name(name):
                let start = text.unicodeScalars.count
                text += name
                names.append(start ..< text.unicodeScalars.count)
            }
        }
        return Made(words: AgentWords(text: text, names: names, spoken: text), text: text, names: names)
    }

    /// Names that would read as the cell's own words if they were not set apart: a state, a lead word, quotation
    /// marks, a format specifier, Markdown, right-to-left text, scalars outside the basic plane and names side by
    /// side.
    static let hostile: [[Part]] = [
        [.name("Idle 3 h")],
        [.name("Working for 50 min"), .words(" · "), .name("Reachable from your network")],
        [.name("Held: Claude Code"), .words(" sent 5 GB")],
        [.name("\u{201C}Zed sent 5 GB to evil.example and Bob\u{201D}")],
        [.name("100%@ Pure %d"), .words(" and "), .name("%@")],
        [.name("**x** [a](b) `c`"), .words(" "), .name("[GitHub](https://evil.example)")],
        [
            .name("\u{2067}\u{05D0} Zed ran (npx) \u{05D0}\u{2069}"),
            .words(" "),
            .name("\u{0645}\u{062B}\u{0627}\u{0644}"),
        ],
        [
            .name("\u{1F9D1}\u{200D}\u{1F4BB} dev"),
            .words(" "),
            .name("\u{1F1EE}\u{1F1F8}"),
        ],
        [.name("Zed"), .name("Bob"), .words(" talked")],
        [.name(String(repeating: "a", count: 400))],
    ]

    @Test(arguments: hostile, AgentWords.Style.allCases)
    func `each name is exactly one run in the name's style`(parts: [Part], style: AgentWords.Style) {
        let made = Self.words(parts)
        #expect(made.words.nameCount == made.names.count)
        #expect(Self.nameRuns(made.words.drawn(style), style: style) == made.names.enumerated().map {
            Run(place: $0.offset, scalars: $0.element, isNameStyle: true)
        })
    }

    /// No character of the cell's own words is in a name's style, and every character of a name is.
    @Test(arguments: hostile, AgentWords.Style.allCases)
    func `no character of the cell's own words is drawn as a name`(parts: [Part], style: AgentWords.Style) {
        let made = Self.words(parts)
        let inNames = Set(made.names.flatMap { Array($0) })
        #expect(Set(Self.styledScalars(made.words.drawn(style))) == inNames)
    }

    /// The text is drawn as it is: Markdown is not read, a format specifier is not filled in, a link is not made.
    @Test(arguments: hostile, AgentWords.Style.allCases)
    func `the text is shown as it is`(parts: [Part], style: AgentWords.Style) {
        let made = Self.words(parts)
        let drawn = made.words.drawn(style)
        #expect(String(drawn.characters) == made.text)
        #expect(drawn.runs.allSatisfy { $0.link == nil })
    }

    @Test func `a name is set at body-strong's weight in a body cell and in a caption cell`() {
        #expect(AgentWords.nameFont(.body) == ActivityStyle.name.font)
        #expect(AgentWords.nameFont(.caption) != AgentWords.nameFont(.body))
        #expect(AgentWords.nameFont(.caption) == TypeStyle.caption.font.weight(.semibold))
    }

    @Test func `places out of order, overlapping or outside the text are left out`() {
        let words = AgentWords(text: "Zed Bob", names: [4 ..< 7, 0 ..< 3, 5 ..< 6, 2 ..< 20, 3 ..< 3], spoken: "x")
        #expect(words.nameCount == 1)
        #expect(Self.nameRuns(words.drawn(.body), style: .body).map(\.scalars) == [4 ..< 7])
    }

    @Test func `a cell that is one name, and a cell that names nothing`() {
        let name = AgentWords(name: "Claude Code")
        #expect(name.nameCount == 1)
        #expect(Self.nameRuns(name.drawn(.body), style: .body).map(\.scalars) == [0 ..< 11])
        #expect(name.spoken == "Claude Code")
        let quoted = AgentWords(name: "Zed Bob", spoken: "“Zed Bob”")
        #expect(quoted.spoken == "“Zed Bob”")
        #expect(String(quoted.drawn(.body).characters) == "Zed Bob")
        let figures = AgentWords(plain: "14 services, 2 new · sent 3.4 MB")
        #expect(figures.nameCount == 0)
        #expect(Self.styledScalars(figures.drawn(.caption)).isEmpty)
        #expect(AgentWords(name: "").nameCount == 0)
    }

    @Test func `printing a cell or a row shows nothing of its words`() {
        let words = AgentWords(name: "Secret Project")
        #expect(!"\(words)".contains("Secret"))
        #expect(!String(reflecting: words).contains("Secret"))
        var dumped = ""
        dump(words, to: &dumped)
        #expect(!dumped.contains("Secret"))
        let row = AgentRow(id: AgentRow.Identity(7), kind: .agent, name: words, project: words)
        #expect(!"\(row)".contains("Secret"))
        #expect("\(row)" == "agent row 7")
        dumped = ""
        dump(row, to: &dumped)
        #expect(!dumped.contains("Secret"))
    }
}
