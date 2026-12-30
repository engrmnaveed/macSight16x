// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// What pressing a row's controls does, and what a row is made of (the lead's rulings G5, G8 and G10 on the review):
/// Pause calls `pause` with its row and never `open`; a row is a button only with `open`, a possible agent never; the
/// buttons name their rows; a possible agent's name and chip are read once; the scope gives up its width before the
/// name; a row of the wrong kind is not kept among the bots.
@MainActor
struct AgentsCommandsTests {
    /// Records what the window was asked to do, by what and for which row.
    final class Recorder {
        var calls: [String] = []
    }

    static func actions(_ recorder: Recorder) -> AgentsActions {
        AgentsActions(
            open: { recorder.calls.append("open \($0)") },
            pause: { recorder.calls.append("pause \($0)") },
            classify: { recorder.calls.append("classify \($0)") }
        )
    }

    // MARK: Pressing

    @Test func `the Pause button calls pause with its row and never open`() {
        let recorder = Recorder()
        let commands = AgentsRowCommands(row: AgentsSamples.claudeCode, actions: Self.actions(recorder))
        commands.pause?()
        #expect(recorder.calls == ["pause agent row 1"])
        commands.classify?()
        #expect(recorder.calls == ["pause agent row 1", "classify agent row 1"], "its own callback, never open")
        commands.open?()
        #expect(recorder.calls.last == "open agent row 1")
        #expect(recorder.calls.count == 3)
    }

    @Test func `a control the window gave no way to press has nothing to press`() {
        let none = AgentsRowCommands(row: AgentsSamples.claudeCode, actions: .none)
        #expect(none.open == nil && none.pause == nil && none.classify == nil)
        let onlyOpen = AgentsRowCommands(row: AgentsSamples.claudeCode, actions: AgentsActions(open: { _ in }))
        #expect(onlyOpen.open != nil && onlyOpen.pause == nil && onlyOpen.classify == nil)
        let onlyPause = AgentsRowCommands(row: AgentsSamples.claudeCode, actions: AgentsActions(pause: { _ in }))
        #expect(onlyPause.open == nil && onlyPause.pause != nil)
    }

    /// A compact row opens by the rule of a full row, with its own identity; a possible agent has no session to open,
    /// whatever the window gives, so it never does.
    @Test func `an agent and a bot open with their own identity, and a possible agent never opens`() {
        let recorder = Recorder()
        let actions = Self.actions(recorder)
        AgentsRowCommands(row: AgentsSamples.storefront, actions: actions).open?()
        AgentsRowCommands(row: AgentsSamples.openClaw, actions: actions).open?()
        #expect(recorder.calls == ["open agent row 2", "open agent row 5"])
        let possible = AgentsRowCommands(row: AgentsSamples.aider, actions: actions)
        #expect(possible.open == nil)
        possible.classify?()
        #expect(recorder.calls.last == "classify agent row 4")
    }

    // MARK: What a row is

    /// The node that makes a row a button is in its body only with `open`: found by reflecting on the value the view
    /// makes, since SwiftUI builds no accessibility tree without an assistive client.
    static func containsButton(_ value: Any, depth: Int = 0) -> Bool {
        guard depth < 60 else { return false }
        if String(reflecting: type(of: value)).hasPrefix("SwiftUI.Button<") {
            return true
        }
        return Mirror(reflecting: value).children.contains { containsButton($0.value, depth: depth + 1) }
    }

    @Test func `a row with no open is no Button, and a row with open is one`() {
        let spoken = SpokenElement(label: "Claude Code")
        let closed = AgentsRowSurface(spoken: spoken, open: nil) { Color.clear }
        #expect(!Self.containsButton(closed.body))
        let opens = AgentsRowSurface(spoken: spoken, open: {}, content: { Color.clear })
        #expect(Self.containsButton(opens.body))
    }

    /// Whether a value, or one inside it, has a type whose name satisfies a test.
    static func contains(_ value: Any, depth: Int = 0, where test: (String) -> Bool) -> Bool {
        guard depth < 60 else { return false }
        if test(String(reflecting: type(of: value))) {
            return true
        }
        return Mirror(reflecting: value).children.contains { contains($0.value, depth: depth + 1, where: test) }
    }

    /// The reading and the heading trait are on the header's button itself: nothing wraps the hairline and the button
    /// together (the lead's ruling G2). That VoiceOver can press the button is held by `AgentsDisclosureTests`.
    @Test func `a crowd group's header carries its reading on the button, not around the hairline`() {
        let group = AgentsCrowd.Group(title: "Working", count: "6 of 9", rows: [AgentsSamples.claudeCode])
        for place in [0, 1] {
            let header = AgentsCrowdHeader(group: group, place: place, isOpen: true) {}
            let body = String(reflecting: type(of: header.body))
            #expect(body.hasPrefix("SwiftUI.VStack<"), "no modifier outside the stack, place \(place)")
            let onButton = Self.contains(header.body) { name in
                name.hasPrefix("SwiftUI.ModifiedContent<") && name.contains("SwiftUI.Button<")
                    && name.contains("AccessibilityAttachmentModifier")
            }
            #expect(onButton, "the reading's modifier is on the button, place \(place)")
        }
    }

    /// Whether the row surface a view makes was given a way to open: found in the view's value by reflection.
    static func surfaceOpens(_ value: Any, depth: Int = 0) -> Bool? {
        guard depth < 60 else { return nil }
        if String(reflecting: type(of: value)).hasPrefix("SightUI.AgentsRowSurface<") {
            let open = Mirror(reflecting: value).children.first { $0.label == "open" }
            return open.map { Mirror(reflecting: $0.value).children.count == 1 }
        }
        for child in Mirror(reflecting: value).children {
            if let found = surfaceOpens(child.value, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    /// A compact row opens by the rule of a full row (the lead's ruling G5): with `open` an agent's and a bot's rows
    /// are buttons, without it none is, and a possible agent's never is, compact or full.
    @Test func `a compact row and a full row are buttons only with open, and a possible agent's never`() {
        let with = AgentsActions(open: { _ in })
        let rows = [AgentsSamples.claudeCode, AgentsSamples.openClaw, AgentsSamples.aider]
        let expected = [true, true, false]
        for (row, opens) in zip(rows, expected) {
            let compact = AgentsCrowdRowView(row: row, place: 0, actions: with).body
            #expect(Self.surfaceOpens(compact) == opens, "a compact row of kind \(row.kind), with open")
            #expect(Self.surfaceOpens(AgentsCrowdRowView(row: row, place: 0, actions: .none).body) == false)
        }
        let variant = AgentsLayout.Variant(hasScope: false, hasSparkline: false, hasPause: false)
        let full = AgentRowView(row: AgentsSamples.claudeCode, place: 0, variant: variant, actions: with).body
        #expect(Self.surfaceOpens(full) == true)
        let none = AgentRowView(row: AgentsSamples.claudeCode, place: 0, variant: variant, actions: .none).body
        #expect(Self.surfaceOpens(none) == false)
        let possible = AgentPossibleRowView(row: AgentsSamples.aider, place: 0, actions: with).body
        #expect(Self.surfaceOpens(possible) == false)
    }

    // MARK: What VoiceOver is told

    /// Four Pause buttons are told apart in the rotor, each by its row's name and project (the lead's ruling G8), so
    /// that two sessions of one agent are too; and a name that reads as something else is the plain reading, quoted by
    /// the name rules, never Sight's words built around it.
    @Test func `the buttons name their rows`() {
        let rows = [AgentsSamples.claudeCode, AgentsSamples.storefront, AgentsSamples.codex, AgentsSamples.openClaw]
        let labels = rows.map { AgentsSpoken.pause($0).label }
        #expect(labels == [
            "Pause, Claude Code, “acme-api”", "Pause, Claude Code, “storefront-web” · Inside Cursor",
            "Pause, Codex, “infra-scripts”", "Pause, OpenClaw",
        ])
        #expect(Set(labels).count == rows.count, "no two buttons read the same")
        #expect(AgentsSpoken.classify(AgentsSamples.aider).label == "Tell Sight what this is, aider")
        let hostile = AgentRow(
            id: AgentRow.Identity(9),
            kind: .agent,
            name: AgentWords(name: "Pause Claude Code", spoken: "“Pause Claude Code”")
        )
        #expect(AgentsSpoken.pause(hostile).label == "Pause, “Pause Claude Code”")
    }

    @Test func `a possible agent's name and its chip's word are read once`() {
        let label = AgentsSpoken.possibleAgent(AgentsSamples.aider).label
        #expect(label.components(separatedBy: "aider").count == 2, "the name once")
        #expect(label.components(separatedBy: AgentsText.possibleAgent).count == 2, "the chip's word once")
        let compact = AgentsSpoken.compact(AgentsSamples.aider).label
        #expect(compact.components(separatedBy: "aider").count == 2)
        #expect(compact.components(separatedBy: AgentsText.possibleAgent).count == 2)
    }

    @Test func `the crowded form's card is filtered only while a filter is in force`() {
        #expect(AgentsSpoken.crowdCard(AgentsSamples.crowd) == "Agents and bots, filtered")
        #expect(AgentsSpoken.crowdCard(AgentsSamples.crowd(working: 2, idle: 2)) == "Agents and bots")
    }

    // MARK: The columns, and the groups

    /// Between the widest and the least, the scope gives up its width first: the name keeps its own until the scope is
    /// at its least.
    @Test func `the scope gives up its width before the name does`() {
        let variant = AgentsLayout.Variant(hasScope: true, hasSparkline: false, hasPause: true)
        let least = AgentsLayout.minimumWidth(variant)
        var seenScopeAtLeast = false
        for width in stride(from: least, through: least + 200, by: 1) {
            let columns = AgentsLayout.columns(width: width, variant)
            let scope = columns.scope ?? 0
            if columns.title < AgentsLayout.titleWidth {
                #expect(scope == AgentsLayout.scopeMinimum, "the name narrowed at \(width), the scope above its least")
            }
            if scope == AgentsLayout.scopeMinimum {
                seenScopeAtLeast = true
            }
        }
        #expect(seenScopeAtLeast)
        #expect(AgentsLayout.columns(width: least, variant).title == AgentsLayout.titleMinimum)
    }

    @Test func `a row of the wrong kind is not kept in the Bots group, and draws no group`() {
        let list = AgentsList(
            status: "s", agents: [AgentsSamples.storefront], bots: [AgentsSamples.claudeCode, AgentsSamples.aider]
        )
        #expect(list.bots.isEmpty && list.rows.map(\.id) == [AgentsSamples.storefront.id])
        let rects = WindowCheck.rects(of: AgentsPreviewContent.content(.list(list)))
        #expect(rects["row.0"] != nil && rects["row.1"] == nil, "only the agent, once")
        #expect(rects["label.1"] == nil, "no Bots group over rows that are not bots")
    }
}
