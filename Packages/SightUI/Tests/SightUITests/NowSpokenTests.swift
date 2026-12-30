// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// What VoiceOver hears of the Now page, word for word (docs/engineering/views.md §16.4).
struct NowSpokenTests {
    private static let samples = NowSamples.self

    @Test func `a row is its name with what goes with it, then what it is doing and what it reached`() {
        let rows = Self.samples.rows.map(NowSpoken.row)
        #expect(rows == [
            SpokenElement(
                label: "Claude Code, “acme-api” · 50 min", value: "Talking to Anthropic. 14 services, 2 new"
            ),
            SpokenElement(
                label: "Claude Code, “storefront-web” · 1 h 15 min", value: "Talking to Anthropic. 5 services"
            ),
            SpokenElement(
                label: "OpenClaw, Always on · 19 days", value: "Talking to Telegram. Today: at least 9 services"
            ),
        ])
        let alone = NowActorRow(id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: "Cursor"))
        #expect(NowSpoken.row(alone) == SpokenElement(label: "Cursor"))
        let noLength = Self.samples.row(1, .agent, "Cursor", in: "acme-api", for: nil)
        #expect(NowSpoken.row(noLength) == SpokenElement(label: "Cursor, “acme-api”"))
    }

    /// What the help tag shows is what is heard first: the name, the project and the length, each of them whole.
    @MainActor
    @Test func `the help tag has the name, the project and the length whole`() {
        let words = "\(NowWrapTests.name), “\(NowWrapTests.project)” · at least 23 h 59 min"
        #expect(NowSpoken.help(NowWrapTests.row) == words)
    }

    /// The lines are Activity's, which may open there. Here they do not, so nothing is heard but the sentence and when.
    @Test func `a line is its sentence and its time, and says nothing of opening`() {
        for line in Self.samples.sinceLines + ActivitySamples.lines {
            let heard = NowSpoken.line(line, now: GlanceSamples.now, formatter: FixedRendering.formatter)
            #expect(heard.label == line.spoken && heard.hint == nil)
            #expect(heard.value == line.shownTime(now: GlanceSamples.now, formatter: FixedRendering.formatter))
        }
    }

    /// What is heard, and what a help tag shows, is the plain reading: a name's own is not what is drawn.
    @Test func `a name is heard from its plain reading, never from what is drawn`() {
        let name = AgentWords(name: "drawn", spoken: "plain")
        let row = NowActorRow(
            id: AgentRow.Identity(1), kind: .agent, name: name, project: name, line: name, places: name
        )
        #expect(NowSpoken.row(row) == SpokenElement(label: "plain, plain", value: "plain plain"))
        #expect(NowSpoken.help(row) == "plain, plain")
    }
}
