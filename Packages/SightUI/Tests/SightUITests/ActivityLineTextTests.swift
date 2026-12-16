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
            case let .lead(word, _):
                offset += word.unicodeScalars.count + 1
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
            case let .lead(word, _): word + " "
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

    // MARK: The lead word (B3; views.md §13.8)

    /// The lead's run, found by its mark, never by reading the text: its scalars, its notice, and whether it is in
    /// the lead's style and its notice's color.
    struct LeadRun {
        let scalars: Range<Int>
        let notice: ActivityLine.Notice
        let styled: Bool
    }

    static func leadRuns(_ line: ActivityLine) -> [LeadRun] {
        let scalars = line.text.unicodeScalars
        return line.text.runs.compactMap { run in
            guard let notice = run[ActivityLeadRun.self] else { return nil }
            let lower = scalars.distance(from: scalars.startIndex, to: run.range.lowerBound)
            let upper = scalars.distance(from: scalars.startIndex, to: run.range.upperBound)
            let styled = run.font == ActivityLead.style.font && run.foregroundColor == ActivityLead.color(notice)
            return LeadRun(scalars: lower ..< upper, notice: notice, styled: styled)
        }
    }

    /// Each notice's lead word is one run in the lead's style and the notice's color; the words after it and the names
    /// keep theirs, and a name that starts like a lead word is never taken for one.
    @Test(arguments: ActivityLine.Notice.allCases)
    func `the lead word is drawn in its notice's style and color, and nothing else is`(notice: ActivityLine.Notice) {
        let word = ["New:", "Held:", "Stopped:"][ActivityLine.Notice.allCases.firstIndex(of: notice) ?? 0]
        let parts: [Part] = [.lead(word, notice), .name("Stopped: Zed"), .words(" tried to reach "), .name("GitHub")]
        let line = Self.line(parts)
        #expect(line.notice == notice && line.hasLead)
        let leads = Self.leadRuns(line)
        #expect(leads.count == 1)
        #expect(leads.first?.scalars == 0 ..< word.unicodeScalars.count)
        #expect(leads.first?.notice == notice)
        #expect(leads.first?.styled == true)
        #expect(Self.nameRuns(line).map(\.scalars) == Self.expected(parts))
        #expect(Self.nameRuns(line).allSatisfy { $0.isNameStyle })
        for run in line.text.runs where run[ActivityLeadRun.self] == nil {
            #expect(run.foregroundColor == nil, "only the lead is colored")
        }
    }

    /// A lead is drawn only with a notice, at the start of the text, inside it and before the first name; otherwise
    /// the line has no lead and draws no glyph, and its notice still counts for the chips.
    @Test func `a lead out of place, or with no notice, is not drawn`() {
        let text = "Stopped: Zed tried to reach GitHub."
        let names = [9 ..< 12, 28 ..< 34]
        let cases: [(Range<Int>?, ActivityLine.Notice?)] = [
            (0 ..< 8, nil), (nil, .stopped), (1 ..< 8, .stopped), (0 ..< 0, .stopped), (0 ..< 10, .stopped),
            (0 ..< 99, .stopped),
        ]
        for (lead, notice) in cases {
            let line = ActivityLine(
                id: .init(1), actor: .agent, text: text, names: names, spoken: text, time: .now, lead: lead,
                notice: notice
            )
            #expect(!line.hasLead, "\(String(describing: lead)) \(String(describing: notice))")
            #expect(Self.leadRuns(line).isEmpty)
            #expect(line.notice == notice)
        }
        let line = ActivityLine(
            id: .init(1), actor: .agent, text: text, names: names, spoken: text, time: .now, lead: 0 ..< 8,
            notice: .stopped
        )
        #expect(line.hasLead && Self.leadRuns(line).map(\.scalars) == [0 ..< 8])
    }

    /// The lead word is the sentence's size and line height at weight 600 (B3: `.t-strong`), which stands in for an
    /// Increase Contrast variant of the status colors (decision #6f).
    @Test func `the lead word is the sentence at weight 600`() {
        let lead = ActivityLead.style
        let sentence = ActivityStyle.sentence
        #expect(lead.weight == .semibold)
        #expect(lead.size == sentence.size && lead.lineHeight == sentence.lineHeight && lead.family == sentence.family)
    }
}
