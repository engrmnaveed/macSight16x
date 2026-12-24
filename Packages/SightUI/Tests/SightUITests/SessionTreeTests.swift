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
            header: Samples.header(state: "\(Samples.running), as of 10:02\u{202F}AM"),
            notReadAgain: Samples.notReadAgain.notReadAgain,
            summary: sampled.summary,
            notice: sampled.notice,
            timeline: sampled.timeline,
            ledger: sampled.ledger
        )
        #expect(Self.readings(of: page) == [
            "Claude Code, Agent, “acme-api”, Running for 50 min, as of 10:02\u{202F}AM",
            "Sight couldn't read this session again. This is how it was at 10:02\u{202F}AM.",
            "In this session Claude Code was connected to at least 16 addresses and ran at least 212 commands.",
            "Sight looks every 5 seconds, so short connections can be missed.",
            "Session timeline",
            "Timeline | 9:12\u{202F}AM to now",
            "Commands | At least 212 commands",
            "Network | At least 16 addresses. Most seen: 45 connections, at 9:14\u{202F}AM.",
            "Each line is up to 2 commands. Each bar is how many connections Sight saw. The tallest is 45.",
            "Files | Sight isn't watching files.",
            "Connected to",
            "Connected to | At least 16 addresses",
            "198.51.100.10", "104.16.3.35", "198.51.100.21", "198.51.100.40", "198.51.100.22", "198.51.100.23",
            "198.51.100.31",
            "This Mac, this Mac only",
            "9 more.",
            "Show all 17",
            "Sight can't see lookups on this Mac, so it has no names for these addresses.",
            "Sight can't see yet how much each app sends or receives.",
        ])
    }

    /// With no row the lines are what the card has to say, so they are read in the rows' place.
    @Test(.readsAccessibilityTree)
    func `lines in the rows' place are read`() {
        let lines = ["Sight hasn't seen any connections.", "Another line."]
        let page = Samples.page(
            timeline: nil,
            ledger: Samples.ledger(caption: nil, [], notes: lines)
        )
        #expect(Self.readings(of: page).suffix(4) == ["Talked to", "Talked to"] + lines)
    }
}
