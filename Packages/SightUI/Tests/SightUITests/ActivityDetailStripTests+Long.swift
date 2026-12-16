// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The strip's longest values at the smallest window (the lead's rulings F4 and F5 on this piece's review): nothing is
/// cut so that its meaning changes.
extension ActivityDetailStripTests {
    typealias Part = ActivitySamples.Part

    /// The long host the review found, which the sentence and the Host field hold.
    static let longHost = "accounts.google.com.verify-login.example"

    /// An actor that does not act, named as the 1× sentence names it.
    static let leftOver: [Part] = [
        .words("A program left over from "), .name("Claude Code"), .words("'s session ("), .name("curl"), .words(")"),
    ]

    /// The strip's longest values: an actor that does not act with its project, a tool counted and not named, a long
    /// host, a first contact at a wide clock time, an amount at least and one not known yet, and the longest verdict;
    /// its sentence holds the host at its end.
    static var longestDetail: ActivityDetail {
        let sentence: [Part] = [
            .lead("Held:", .held), .words("a program left over from "), .name("Claude Code"), .words("'s session ("),
            .name("curl"), .words(") tried to send data to "), .name(longHost), .words("."),
        ]
        return ActivityDetail(
            sentence: ActivitySamples.line(30, .agent, minutesAgo: 1416, sentence),
            who: ActivityTableSamples.cell(leftOver + [.words(" · "), .name("acme-api")]),
            tool: ActivityTableSamples.cell([.words("Not named · 3 connections")]),
            host: ActivityTableSamples.cell([.name(longHost)], style: .data),
            firstSeen: "New · first seen 10:26\u{202F}AM"
        )
    }

    /// A row of yesterday at 10:26 with the strip's longest values.
    static let longest = ActivityTableRow(
        id: ActivityLine.Identity(30),
        actor: .agent,
        time: ActivitySamples.now.addingTimeInterval(-84960),
        notice: .held,
        who: ActivityTableSamples.cell(leftOver),
        what: ActivityTableSamples.cell([.words("Tried to send at least 999 KB")]),
        destination: ActivityTableSamples.cell([.words("Not recognized")]),
        destinationDetail: ActivityTableSamples.cell([.name(longHost)], style: .dataSmall),
        sent: ActivityAmount(kind: .atLeast, text: "At least 999 KB", bytes: 999_000),
        received: ActivityTableSamples.notKnownYet,
        verdict: .heldAnswerNotKnown,
        verdictText: "Held, answer not known",
        detail: longestDetail
    )

    /// The longest row selected among a few of the sample day's, what fits the smallest window above its strip.
    static let longestTimeline = ActivityTimeline(
        lines: [], rows: Array(ActivityTableSamples.rows.prefix(2)) + [longest], now: ActivitySamples.now,
        depth: .detail
    )

    /// No value of the strip is cut so that its meaning changes: at the smallest window, a value that does not fit its
    /// column wraps onto a second line, a time keeping its AM or PM; the sentence wraps and keeps its host whole; the
    /// Host alone stays on one line, cut at its head. At the first window the same First seen fits one line.
    @Test func `at the smallest window a long value wraps, and only the Host is cut`() throws {
        let rects = WindowCheck.rects(of: Self.content(
            Self.longestTimeline, selection: Self.longest.id, size: Self.minimum
        ))
        let strip = try #require(rects["strip"])
        let content = try #require(rects["content"])
        #expect(strip.maxY <= content.maxY, "the strip is inside the smallest window")
        let fields = try #require(rects["strip.fields"])
        let column = ActivityLayout.stripColumn(width: fields.width)
        for name in ["firstSeen", "tool", "verdict", "who"] {
            let value = try #require(rects["strip.value.\(name)"], "\(name)")
            #expect(value.height >= 35.5, "\(name) takes a second line: \(value.height)")
            #expect(value.width <= column + 0.5, "\(name) stays in its column")
        }
        let host = try #require(rects["strip.value.host"])
        expectRect(rects, "strip.value.host", height: 18)
        #expect(host.width <= column + 0.5)
        let sentence = try #require(rects["strip.sentence"])
        #expect(sentence.height >= 35.5, "the sentence wraps: \(sentence.height)")
        #expect(sentence.maxX <= strip.maxX - 12 + 0.5)
        let who = try #require(rects["strip.field.who"])
        let verdict = try #require(rects["strip.field.verdict"])
        #expect(verdict.minY >= who.maxY + 8 - 0.5, "the second row of fields under the first's tallest")
        let wide = WindowCheck.rects(of: Self.content(Self.longestTimeline, selection: Self.longest.id))
        expectRect(wide, "strip.value.firstSeen", height: 18)
    }
}
