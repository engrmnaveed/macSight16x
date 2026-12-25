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
            SpokenElement(label: "Cursor, “storefront-web” · 1 h 15 min", value: "Talking to Anthropic. 6 services"),
            SpokenElement(
                label: "OpenClaw, Always on · 19 days", value: "Talking to Telegram. Today: at least 9 services"
            ),
        ])
        let alone = NowActorRow(id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: "Cursor"))
        #expect(NowSpoken.row(alone) == SpokenElement(label: "Cursor"))
    }

    /// What is heard, and what a help tag shows, is the plain reading: a name's own is not what is drawn.
    @Test func `a name is heard from its plain reading, never from what is drawn`() {
        let name = AgentWords(name: "drawn", spoken: "plain")
        let row = NowActorRow(
            id: AgentRow.Identity(1), kind: .agent, name: name, about: name, line: name, places: name
        )
        #expect(NowSpoken.row(row) == SpokenElement(label: "plain, plain", value: "plain plain"))
        #expect(NowSpoken.help(row) == "plain, plain")
    }
}
