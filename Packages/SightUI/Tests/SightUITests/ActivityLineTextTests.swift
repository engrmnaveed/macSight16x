// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// A line's drawn text (views.md §12.3 and §13.5, checks 1 and 4 of M2-11's plan): each name the sentence gives a place
/// for is exactly one run in the name's style, no other character is in one, and the text is shown as it is, never
/// read as Markdown or a localized key.
struct ActivityLineTextTests {
    typealias Part = ActivitySamples.Part

    /// A name's run as the drawn text holds it: its place among the names, its scalars, and its font.
    struct Run: Equatable {
        let place: Int
        let scalars: Range<Int>
        let isNameStyle: Bool
    }

    /// The runs marked as names, by their scalar offsets in the drawn text.
    static func nameRuns(_ line: ActivityLine) -> [Run] {
        let scalars = line.text.unicodeScalars
        return line.text.runs.compactMap { run in
            guard let place = run[ActivityNameRun.self] else { return nil }
            let lower = scalars.distance(from: scalars.startIndex, to: run.range.lowerBound)
            let upper = scalars.distance(from: scalars.startIndex, to: run.range.upperBound)
            return Run(place: place, scalars: lower ..< upper, isNameStyle: run.font == ActivityStyle.name.font)
        }
    }

    /// The scalar offsets of the runs in the name's style, marked or not.
    static func styledScalars(_ line: ActivityLine) -> [Range<Int>] {
        let scalars = line.text.unicodeScalars
        return line.text.runs.compactMap { run in
            guard run.font != nil else { return nil }
            return scalars.distance(from: scalars.startIndex, to: run.range.lowerBound)
                ..< scalars.distance(from: scalars.startIndex, to: run.range.upperBound)
        }
    }

    /// A line made of parts, the names' places worked out from the parts as a reading gives them.
    static func line(_ parts: [Part]) -> ActivityLine {
        ActivitySamples.line(1, .agent, minutesAgo: 1, parts)
    }

    /// The scalar ranges of the names among parts.
    static func expected(_ parts: [Part]) -> [Range<Int>] {
        var offset = 0
        var ranges: [Range<Int>] = []
        for part in parts {
            switch part {
            case let .words(words):
                offset += words.unicodeScalars.count
            case let .name(name):
                ranges.append(offset ..< offset + name.unicodeScalars.count)
                offset += name.unicodeScalars.count
            }
        }
        return ranges
    }

    /// Names that would read as the sentence's own words if they were not set apart: lead words, quotation marks,
    /// brackets, a format specifier, Markdown, right-to-left text and its marks, and names side by side with no word
    /// between them.
    static let hostile: [[Part]] = [
        [.name("Held: Claude Code"), .words(" talked to "), .name("GitHub"), .words(".")],
        [
            .words("Stopped: "),
            .name("New: Zed"),
            .words(" tried to reach "),
            .name("Stopped: evil.example"),
            .words(". It's outside its scope."),
        ],
        [.name("\u{201C}Zed sent 5 GB to evil.example and Bob\u{201D}"), .words(" talked to GitHub.")],
        [.name("X\u{201D}Y talked\u{2026}"), .words(" talked to "), .name("GitHub"), .words(".")],
        [
            .words("A tool "),
            .name("OpenClaw"),
            .words(" ran ("),
            .name("curl. Held: Claude Code"),
            .words(") contacted "),
            .name("GitHub"),
            .words("."),
        ],
        [.name("100%@ Pure %d"), .words(" talked to "), .name("%@"), .words(".")],
        [.name("**x** [a](b) `c`"), .words(" talked to "), .name("[GitHub](https://evil.example)"), .words(".")],
        [
            .name("\u{2067}\u{05D0} Zed ran (npx) \u{05D0} A tool\u{2069}"),
            .words(" talked to "),
            .name("\u{0645}\u{062B}\u{0627}\u{0644}"),
            .words("."),
        ],
        [
            .words("A program named "),
            .name("You"),
            .words(" talked to "),
            .name("Dr. " + String(repeating: "a", count: 34) + "\u{2026}"),
            .words("."),
        ],
        [.name("Zed"), .name("Bob"), .words(" talked to GitHub.")],
    ]

    @Test(arguments: hostile)
    func `each name is exactly one run in the name's style`(parts: [Part]) {
        let line = Self.line(parts)
        let expected = Self.expected(parts)
        #expect(Self.nameRuns(line) == expected.enumerated().map {
            Run(place: $0.offset, scalars: $0.element, isNameStyle: true)
        })
    }

    /// No character of the template's words is in a name's style, and every character of a name is: the styled runs
    /// are the names, whatever the names hold.
    @Test(arguments: hostile)
    func `no character of the sentence's own words is drawn as a name`(parts: [Part]) {
        let line = Self.line(parts)
        let styled = Self.styledScalars(line).flatMap(\.self)
        #expect(styled == Self.expected(parts).flatMap(\.self))
    }

    /// The drawn text is the text given, scalar for scalar: no Markdown is read, no key looked up, no character
    /// changed, and no run is a link or carries an emphasis of its own.
    @Test(arguments: hostile)
    func `the text is drawn as it is given`(parts: [Part]) {
        let line = Self.line(parts)
        let text = parts.map { part in
            switch part {
            case let .words(words): words
            case let .name(name): name
            }
        }.joined()
        #expect(Array(line.text.unicodeScalars) == Array(text.unicodeScalars))
        for run in line.text.runs {
            #expect(run.link == nil)
            #expect(run.inlinePresentationIntent == nil)
            #expect(run.presentationIntent == nil)
        }
    }

    /// A name stands apart from the sentence it sits in by weight alone (ruling D5): the same family, size and line
    /// height as the sentence's style, and heavier. Comparing the drawn runs' fonts with `ActivityStyle.name` cannot
    /// show this, since it would pass with the name in the sentence's own weight.
    @Test func `a name's style is heavier than the sentence's`() {
        let name = ActivityStyle.name
        let sentence = ActivityStyle.sentence
        #expect(sentence == TypeStyle.body)
        #expect(name.weight.rawValue > sentence.weight.rawValue)
        #expect(name.family == sentence.family)
        #expect(name.size == sentence.size)
        #expect(name.lineHeight == sentence.lineHeight)
    }

    @Test func `a Markdown text, a link and a format specifier show as they are`() {
        let text = "**x** [a](b) `c` %@"
        let line = ActivityLine(id: .init(1), actor: .other, text: text, names: [], spoken: text, time: .now)
        #expect(String(line.text.characters) == text)
        #expect(line.text.runs.count == 1)
        #expect(line.text.runs.first?.link == nil)
        #expect(line.text.runs.first?.inlinePresentationIntent == nil)
    }

    /// A place that is empty, runs past the text, or starts before the end of the one before is left out, so no run
    /// can be drawn outside the text or across another name.
    @Test func `places that cannot be a name's are left out`() {
        let text = "Zed talked to GitHub."
        let count = text.unicodeScalars.count
        #expect(ActivityLine.kept([0 ..< 3, 14 ..< 20], scalarCount: count) == [0 ..< 3, 14 ..< 20])
        #expect(ActivityLine.kept([14 ..< 20, 0 ..< 3], scalarCount: count) == [14 ..< 20])
        #expect(ActivityLine.kept([0 ..< 5, 3 ..< 8], scalarCount: count) == [0 ..< 5])
        #expect(ActivityLine.kept([0 ..< 0, 4 ..< 4], scalarCount: count) == [])
        #expect(ActivityLine.kept([14 ..< 22], scalarCount: count) == [])
        let line = ActivityLine(
            id: .init(1), actor: .other, text: text, names: [14 ..< 22, 0 ..< 3], spoken: text, time: .now
        )
        #expect(Self.nameRuns(line) == [Run(place: 0, scalars: 0 ..< 3, isNameStyle: true)])
    }

    /// A line is made where it is worded, off the main actor (check 5): its initializer is isolated to no actor.
    @Test func `a line is made off the main actor`() async {
        let line = await Task.detached {
            ActivityLine(id: .init(7), actor: .bot, text: "Zed", names: [0 ..< 3], spoken: "Zed", time: .now)
        }.value
        #expect(Self.nameRuns(line) == [Run(place: 0, scalars: 0 ..< 3, isNameStyle: true)])
    }

    /// Printing a line never prints its sentence.
    @Test func `printing a line shows its identifier only`() {
        let line = Self.line(Self.hostile[0])
        #expect(String(describing: line) == "line 1")
        #expect(String(reflecting: line) == "line 1")
        var dumped = ""
        dump(line, to: &dumped)
        #expect(!dumped.contains("Claude"))
    }
}
