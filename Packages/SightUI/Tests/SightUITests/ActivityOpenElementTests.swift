// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// What a line that opens and an hour that folds hand to VoiceOver (views.md §13.8), read from the accessibility tree
/// the view gives, and what pressing them does. `ActivitySpokenTests` holds the words.
@Suite(.readsAccessibilityTree) @MainActor
struct ActivityOpenElementTests {
    /// The timeline with what is open in it kept, as the section keeps it.
    private struct Host: View {
        let timeline: ActivityTimeline
        @State var opened = ActivityOpened()

        var body: some View {
            ActivityTimelineView(timeline, filter: .all, opened: $opened)
                .environment(\.activityTimelineScrolls, false)
        }
    }

    private static func tree(_ timeline: ActivityTimeline) -> (tree: AccessibilityTree, host: Host) {
        let host = Host(timeline: timeline)
        return (AccessibilityTree(host, size: CGSize(width: 924, height: 1400)), host)
    }

    /// What the elements of a tree say, in the order they are read.
    private static func said(_ tree: AccessibilityTree) -> [String] {
        tree.elements.filter { !$0.label.isEmpty }
            .map { $0.value.isEmpty ? $0.label : "\($0.label) (\($0.value))" }
    }

    private static let claude = "Claude Code was connected to 13 addresses."

    @Test func `a line that opens is one button, and one that does not is read as before`() {
        let tree = Self.tree(ActivitySamples.looks).tree
        let opens = ActivitySamples.looks.lines.filter { $0.addresses != nil }
        #expect(tree.buttons.map(\.label) == opens.map(\.spoken))
        #expect(tree.buttons.allSatisfy { $0.value.hasSuffix("Collapsed") })
        let said = Self.said(tree)
        #expect(said.contains("\(Self.claude) (50 min ago, Collapsed)"))
        #expect(said.contains("Safari was online. (9:00\u{202F}AM)"))
        #expect(said.count == 1 + 2 + ActivitySamples.looks.lines.count + ActivitySamples.looks.gaps.count)
    }

    /// Each address is read after its line, with when it was seen, and pressing the line again puts them away.
    @Test func `pressing a line opens it to its addresses, each read with its times`() throws {
        let (tree, host) = Self.tree(ActivitySamples.looks)
        let before = Self.said(tree)
        #expect(try #require(tree.button(Self.claude)).press())
        tree.show(host)
        let said = Self.said(tree)
        let place = try #require(said.firstIndex(of: "\(Self.claude) (50 min ago, Expanded)"))
        #expect(said.count == before.count + 13)
        #expect(said[place + 1] == "198.51.100.42, between 9:35\u{202F}AM and 9:38\u{202F}AM")
        #expect(said[place + 2] == "2001:db8::1f, 9:33\u{202F}AM")
        #expect(said[place + 13] == "198.51.100.21, between 9:12\u{202F}AM and 9:39\u{202F}AM")
        #expect(try #require(tree.button(Self.claude)).press())
        tree.show(host)
        #expect(Self.said(tree) == before)
    }

    @Test func `pressing an hour opens it, and pressing it again closes it`() throws {
        let (tree, host) = Self.tree(ActivitySamples.longDay)
        let before = Self.said(tree)
        let closed = "9:00\u{202F}AM to 10:00\u{202F}AM. Claude Code, Codex, OpenClaw, and 7 more."
        #expect(before.contains("\(closed) (24 events, Collapsed)"))
        #expect(before.contains("10:00\u{202F}AM to now (4 events, Expanded)"))
        #expect(before.contains("Sight wasn't running from 3:25\u{202F}AM to 3:50\u{202F}AM. (3:50\u{202F}AM)"))
        let opens = ActivitySamples.longDay.lines.count { line in
            line.addresses != nil && line.time >= ActivitySamples.hour(10)
        }
        #expect(tree.buttons.count == 11 + opens, "each hour's header, and each line that opens of the open hour")
        #expect(try #require(tree.button(closed)).press())
        tree.show(host)
        let said = Self.said(tree)
        #expect(said.count == before.count + 24)
        #expect(said.contains("9:00\u{202F}AM to 10:00\u{202F}AM (24 events, Expanded)"))
        #expect(try #require(tree.button("9:00\u{202F}AM to 10:00\u{202F}AM")).press())
        tree.show(host)
        #expect(Self.said(tree) == before)
    }

    /// The hour of what is still connected is closed to begin with, says so, and has that line read right under it.
    /// Opening it reads the rest.
    @Test func `an hour with something still connected is closed and still reads that line`() throws {
        let (tree, host) = Self.tree(ActivitySamples.longDay)
        let before = Self.said(tree)
        let header = "6:00\u{202F}AM to 7:00\u{202F}AM. Claude Code, Codex, OpenClaw, and 7 more."
        let connected = "Slack is connected to 198.51.100.90. (6:22\u{202F}AM)"
        let place = try #require(before.firstIndex(of: "\(header) (24 events, 1 still connected, Collapsed)"))
        #expect(before[place + 1] == connected && before[place + 2].hasPrefix("5:00\u{202F}AM to 6:00\u{202F}AM"))
        #expect(try #require(tree.button(header)).press())
        tree.show(host)
        let said = Self.said(tree)
        #expect(said.contains("6:00\u{202F}AM to 7:00\u{202F}AM (24 events, Expanded)"))
        #expect(said.contains(connected) && said.count == before.count + 23)
        #expect(try #require(tree.button("6:00\u{202F}AM to 7:00\u{202F}AM")).press())
        tree.show(host)
        #expect(Self.said(tree) == before)
    }

    /// While the page is shown the connection ends: its line goes with the others of its hour, and no other hour moves.
    @Test func `a line of what is not connected any more is put away with its hour`() {
        let day = ActivitySamples.longDay
        let lines = day.lines.map { line in
            line.isGoingOn && line.time < ActivitySamples.hour(7) ? ActivityLine(
                id: line.id, actor: line.actor, text: "Slack was connected to 198.51.100.90.", names: [],
                spoken: "Slack was connected to 198.51.100.90.", time: line.time
            ) : line
        }
        let (tree, _) = Self.tree(day)
        let before = Self.said(tree)
        tree.show(Host(timeline: ActivityTimeline(
            lines: lines, now: day.now, depth: .glance, gaps: day.gaps, notes: day.notes, covers: day.covers,
            programs: day.programs
        )))
        let said = Self.said(tree)
        #expect(said.count == before.count - 1 && !said
            .contains { $0.hasPrefix("Slack was connected to 198.51.100.90") })
        #expect(said.contains { $0.hasPrefix("6:00\u{202F}AM to 7:00") && $0.hasSuffix("(24 events, Collapsed)") })
    }
}
