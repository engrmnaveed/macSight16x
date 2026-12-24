// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// What VoiceOver, Voice Control and Switch Control get of a session's page, in the order they are read (views.md §5.4,
/// §14.8). `SessionSpokenTests` holds the words of each reading; this holds that every part of the page has one, with
/// its value: a line that is drawn and not read keeps from one person what it says to another.
@MainActor
struct SessionTreeTests {
    typealias Samples = SessionSamples

    /// Each element's label, and its value after a bar where it gives one.
    private static func readings(of page: AgentSessionPage) -> [String] {
        let size = CGSize(width: 972, height: 1200)
        return AccessibilityTree(SessionPreviewContent.content(page, size: size), size: size).elements.map { element in
            [element.label, element.value].filter { !$0.isEmpty }.joined(separator: " | ")
        }
    }

    /// The first release's page with every line it can have, as it was last read.
    @Test(.readsAccessibilityTree)
    func `every line of a page is read, in the order drawn`() {
        let sampled = Samples.sampled
        let page = AgentSessionPage(
            id: sampled.id,
            header: Samples.notReadAgain.header,
            notReadAgain: Samples.notReadAgain.notReadAgain,
            summary: sampled.summary,
            notice: sampled.notice,
            timeline: sampled.timeline,
            ledger: sampled.ledger
        )
        let addresses = [
            ("198.51.100.10", 118), ("104.16.3.35", 41), ("198.51.100.21", 13), ("198.51.100.40", 12),
            ("198.51.100.22", 7), ("198.51.100.23", 3), ("198.51.100.31", 3),
        ].map { "Not named yet, \($0), Seen only, at least \($1) connections" }
        #expect(Self.readings(of: page) == [
            "Claude Code, Agent, “acme-api”, Working for 50 min, as of 10:02\u{202F}AM",
            "Sight couldn't read this session again. This is how it was at 10:02\u{202F}AM.",
            "In this session Claude Code talked to at least 1 service and at least 16 addresses and ran at least 212 "
                + "commands.",
            "Sight looks every 5 seconds, so short connections can be missed.",
            "Session timeline",
            "Timeline | 9:12\u{202F}AM to now",
            "Commands | At least 212 commands",
            "Network | At least 1 service and at least 16 addresses. Busiest: 45 connections, at 9:14\u{202F}AM.",
            "Each line is up to 2 commands. Each bar is how many connections Sight saw. The tallest is 45.",
            "Files | Sight isn't watching files.",
            "Talked to",
            "Talked to | At least 1 service and at least 16 addresses, grouped by what they are",
            "This Mac, This Mac, this Mac only, Seen only, at least 9 connections",
        ] + addresses + [
            "9 more.",
            "Show all 17",
            "Sight can't see the names of these addresses, or how much data moved.",
        ])
    }

    /// With no row the lines are what the card has to say, so they are read in the rows' place.
    @Test(.readsAccessibilityTree)
    func `lines in the rows' place are read`() {
        let lines = ["Sight hasn't seen any connections.", "Another line."]
        let page = Samples.page(
            timeline: nil,
            ledger: AgentSessionLedger(caption: nil, rows: [], notes: lines.map { AgentWords(plain: $0) })
        )
        #expect(Self.readings(of: page).suffix(4) == ["Talked to", "Talked to"] + lines)
    }
}
