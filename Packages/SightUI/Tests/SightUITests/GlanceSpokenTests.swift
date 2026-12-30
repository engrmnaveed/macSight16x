// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// What VoiceOver hears of what stands under Glance's strip, word for word (docs/engineering/views.md §16.2).
struct GlanceSpokenTests {
    private static let samples = GlanceActorsSamples.self

    @Test func `a row is its name, its project and what it is doing`() {
        #expect(GlanceSpoken.row(Self.samples.claudeCode).label == "Claude Code, “acme-api”, Talking to Anthropic")
        #expect(GlanceSpoken.row(Self.samples.openClaw).label == "OpenClaw, Always on · 19 days")
        let alone = GlanceActorRow(id: AgentRow.Identity(1), kind: .agent, name: AgentWords(name: "Cursor"))
        #expect(GlanceSpoken.row(alone).label == "Cursor")
    }

    @Test func `the button says what it does now`() throws {
        let opens = try #require(Self.samples.claudeCode.opens)
        #expect(GlanceSpoken.disclosure(opens, isOpen: false).label == "Show what Claude Code is talking to")
        #expect(GlanceSpoken.disclosure(opens, isOpen: true).label == "Hide what Claude Code is talking to")
        #expect(GlanceSpoken.online(isOpen: false).label == "Show the apps that are online")
        #expect(GlanceSpoken.online(isOpen: true).label == "Hide the apps that are online")
    }

    /// The arrows are not read, so the amounts are the caller's words for both. Where neither is drawn neither is said.
    @Test func `a place is its name, what goes with it and both amounts`() {
        let labels = Self.samples.claudeCodePlaces.rows.map { GlanceSpoken.place($0).label }
        #expect(labels == [
            "npm, registry.npmjs.org, received 38 MB and sent 120 KB",
            "GitHub, github.com and 2 more, received 14 MB and sent 2.1 MB",
            "Anthropic, api.anthropic.com, received 6.2 MB and sent 940 KB",
        ])
        #expect(GlanceSpoken.place(Self.samples.sampledPlaces.rows[0]).label == "198.51.100.10")
        let unknown = GlancePlaceRow(title: GlanceActorsSamples.cell("npm"), spokenAmounts: "not known")
        #expect(GlanceSpoken.place(unknown).label == "npm")
        let oneWay = GlancePlaceRow(
            title: ActivityCellText(text: "npm", names: [], spoken: "npm"), sent: "1 KB", spokenAmounts: "sent 1 KB"
        )
        #expect(GlanceSpoken.place(oneWay).label == "npm, sent 1 KB")
    }

    @Test func `a program is its name and whose it is`() throws {
        let programs = Self.samples.online.programs
        #expect(GlanceSpoken.program(programs[0]).label == "Safari")
        #expect(try GlanceSpoken.program(#require(programs.last)).label == "Slack, Another account on this Mac")
    }

    /// What is heard, and what a help tag shows, is the plain reading: a name's own is not what is drawn.
    @Test func `a name is heard from its plain reading, never from what is drawn`() {
        let name = AgentWords(name: "drawn", spoken: "plain")
        let row = GlanceActorRow(
            id: AgentRow.Identity(1), kind: .agent, name: name, project: name, line: name,
            opens: GlanceActorRow.Disclosure(show: name, hide: name)
        )
        let cell = ActivityCellText(text: "drawn", names: [], spoken: "plain")
        let program = GlanceOnline.Program(name: name)
        let heard = [
            GlanceSpoken.row(row).label, GlanceSpoken.help(row), GlanceSpoken.help(program),
            GlanceSpoken.disclosure(GlanceActorRow.Disclosure(show: name, hide: name), isOpen: true).label,
            GlanceSpoken.place(GlancePlaceRow(title: cell, detail: cell, spokenAmounts: "")).label,
            GlanceSpoken.program(program).label,
        ]
        for words in heard {
            #expect(words.contains("plain") && !words.contains("drawn"))
        }
    }
}

/// The same region as VoiceOver, Voice Control and Switch Control get it, read from the accessibility tree: every row
/// is there in its order, each button is an element of its own that can be pressed and reports its part, and a part
/// that opens is read under its button (docs/engineering/views.md §5.4, §16.2).
@Suite(.readsAccessibilityTree) @MainActor
struct GlanceActorsAccessibilityTests {
    /// What was pressed, in order.
    @MainActor
    private final class Pressed {
        var log: [String] = []

        var actions: GlanceActorActions {
            GlanceActorActions(
                toggle: { part in
                    switch part {
                    case let .row(id): self.log.append("row \(id.rawValue)")
                    case .online: self.log.append("online")
                    }
                },
                openAgents: { self.log.append("agents") }
            )
        }
    }

    private let pressed = Pressed()

    private func tree(_ actors: GlanceActors) throws -> AccessibilityTree {
        try AccessibilityTree(#require(GlanceActorsRegion(actors, actions: pressed.actions)))
    }

    /// What each element is heard as. A sentence has no label of its own: its words are its value.
    private static func heard(_ tree: AccessibilityTree) -> [String] {
        tree.elements.map { $0.label.isEmpty ? $0.value : $0.label }
    }

    private func heard(_ actors: GlanceActors) throws -> [String] {
        try Self.heard(tree(actors))
    }

    /// Glance whole, in a state of its previews.
    private func glance(_ name: String) throws -> AccessibilityTree {
        let shot = try #require(GlanceActorsPreviewContent.shots[name])
        return AccessibilityTree(GlanceActorsPreviewContent.content(shot).frame(width: 348))
    }

    private static let rows = [
        "Claude Code, “acme-api”, Talking to Anthropic", "Show what Claude Code is talking to in acme-api",
        "Claude Code, “storefront-web”, Talking to Anthropic", "Show what Claude Code is talking to in storefront-web",
        "OpenClaw, Always on · 19 days", "Show what OpenClaw is talking to",
        "Codex, “infra-scripts”, Idle 22 min", "Show what Codex is talking to",
    ]
    private static let online = ["5 apps and macOS are also online.", "Show the apps that are online"]

    @Test func `the rows are read in their order, each with its button after it`() throws {
        let tree = try tree(GlanceActorsSamples.withApps)
        #expect(Self.heard(tree) == ["Active now", "Active now"] + Self.rows + Self.online)
        #expect(tree.elements.prefix(2).map(\.role) == ["AXGroup", "AXHeading"])
        #expect(tree.buttons.count == 5)
    }

    @Test func `an open row reads its places after its button, then the way to the rest`() throws {
        let words = try heard(GlanceActorsSamples.claudeCodeOpen)
        #expect(words == ["Active now", "Active now", Self.rows[0], "Hide what Claude Code is talking to in acme-api"]
            + GlanceActorsSamples.claudeCodePlaces.rows.map { GlanceSpoken.place($0).label }
            + ["11 more services in Agents"] + Self.rows.dropFirst(2) + Self.online)
        #expect(try tree(GlanceActorsSamples.claudeCodeOpen).button("11 more services in Agents") != nil)
        #expect(try heard(GlanceActorsSamples.openClawOpen).contains("Today"))
    }

    @Test func `the open line reads its programs after its button`() throws {
        #expect(try heard(GlanceActorsSamples.onlineOpen).suffix(7) == [
            "5 apps and macOS are also online.", "Hide the apps that are online",
            "Safari", "Slack", "Mail", "Zoom", "Slack, Another account on this Mac",
        ])
    }

    @Test func `each button reports its own part`() throws {
        let tree = try tree(GlanceActorsSamples.veryMuch)
        for label in [
            "Show what Claude Code is talking to in billing-service",
            "Show what Claude Code is talking to in storefront-web", "Open Agents to see all of them",
            "Show the apps that are online",
        ] {
            let button = try #require(tree.button(label), "\(label)")
            #expect(button.press(), "\(label) cannot be pressed")
            #expect(button.frame.width >= 28 && button.frame.height >= 28, "\(label) is \(button.frame.size)")
        }
        #expect(pressed.log == ["row 2", "row 3", "agents", "online"])
        let open = try self.tree(GlanceActorsSamples.claudeCodeOpen)
        try #require(open.button("11 more services in Agents")).press()
        try #require(open.button("Hide what Claude Code is talking to in acme-api")).press()
        #expect(pressed.log.suffix(2) == ["agents", "row 1"])
    }

    /// A press changes the value, and the same button stands in the same place with its other words.
    @Test func `a row that opens keeps its button`() throws {
        let tree = try tree(GlanceActorsSamples.withApps)
        let before = try #require(tree.button("Show what Claude Code is talking to in acme-api")).frame
        try tree.show(#require(GlanceActorsRegion(GlanceActorsSamples.claudeCodeOpen, actions: pressed.actions)))
        #expect(tree.button("Hide what Claude Code is talking to in acme-api")?.frame == before)
        #expect(tree.button("Show what Claude Code is talking to in acme-api") == nil)
    }

    @Test func `the states are read as one thing each`() throws {
        #expect(try heard(.loading(.activeNow)) == ["Active now, loading"])
        #expect(try heard(.loading(.runningNow)) == ["Running now, loading"])
        #expect(try heard(GlanceActorsSamples.unavailable) == ["Connections aren't visible yet."])
        #expect(try heard(GlanceActorsSamples.empty) == [
            "Nothing yet. Activity appears here as soon as something on your Mac goes online.",
        ])
        let behind = try heard(GlanceActorsSamples.behind)
        #expect(try #require(behind.last).hasPrefix("Sight has read connections only through 08:00, so any made"))
        #expect(behind.contains("Show what Claude Code was connected to"))
        // The region's name and its heading: neither says "now" over what was so at 08:00.
        #expect(behind.prefix(2) == ["Running", "Running"])
    }

    /// Where connections are only looked at now and then, nothing that is heard says that anyone talks, works, is idle
    /// or is active: a look sees none of it (the lead's rulings N1 and N2 on M2-14).
    @Test func `on a day of looks nothing is heard of talk or of work`() throws {
        let words = try heard(GlanceActorsSamples.sampled)
        #expect(words == [
            "Running now", "Running now", "Claude Code, “acme-api”, Connected to 3 addresses",
            "Hide what Claude Code was connected to", "Today", "198.51.100.10",
            "2001:db8:85a3:12f4:9c1e:8a2e:370:7334", "198.51.100.12", "At least 2 more addresses in Agents",
            "Codex, “infra-scripts”, Running for 1 h 57 min", "Show what Codex was connected to",
            "At least 3 apps and macOS are also online.", "Show the apps that are online",
        ])
        for word in try heard(GlanceActorsSamples.sampled) + Self.heard(glance("glance-actors-sampled")) {
            for claim in ["talking", "Talking", "orking", "dle", "ctive", "quiet"] {
                #expect(!word.contains(claim), "\(word)")
            }
        }
    }

    /// The whole of Glance: what needs the person comes after the header and before the vitals, and nothing under the
    /// strip answers a key.
    @Test func `what needs the person is read before the vitals`() throws {
        let tree = try glance("glance-actors-needs-you")
        let words = Self.heard(tree)
        let header = try #require(words.firstIndex { $0.hasPrefix("One thing needs you now.") })
        let card = try #require(words.firstIndex(of: "What needs you now"))
        let vitals = try #require(words.firstIndex(of: "CPU"))
        let heading = try #require(words.firstIndex(of: "Active now"))
        #expect(header < card && card < vitals && vitals < heading)
        #expect(!tree.takesShortcut("\r", code: 36) && !tree.takesShortcut(" ", code: 49))
    }

    @Test func `while nothing is known the header says that it is loading`() throws {
        let words = try Self.heard(glance("glance-actors-loading"))
        #expect(words.first { !$0.isEmpty } == "Loading status")
        #expect(!words.contains { $0.contains("All quiet") })
    }
}
