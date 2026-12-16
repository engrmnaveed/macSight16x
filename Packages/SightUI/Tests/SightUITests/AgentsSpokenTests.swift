// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// What VoiceOver reads for the Agents list, word for word (views.md §14.4): a row's label is its cells' plain
/// readings in the order they are drawn, so no name can be heard as a state, and a cell that is not drawn is not
/// read. Whether a view attaches each of these needs an accessibility harness, which is M1-17's (views.md §3).
struct AgentsSpokenTests {
    typealias Samples = AgentsSamples

    @Test func `an agent's row is its name, state, project and totals, in the order drawn`() {
        #expect(AgentsSpoken.row(Samples.claudeCode, showsScope: false) == SpokenElement(
            label: "Claude Code, Working for 50 min, acme-api, 14 services, 2 new · sent 3.4 MB"
        ))
        #expect(AgentsSpoken.row(Samples.codex, showsScope: false).label
            == "Codex, Idle 22 min · active 1 h 35 min today, infra-scripts, 4 services · sent 210 KB")
    }

    @Test func `a bot's row ends with its exposure, in words`() {
        #expect(AgentsSpoken.row(Samples.openClaw, showsScope: false).label
            == "OpenClaw, Always on · 19 days, 9 services · sent 640 KB, Reachable from your network")
    }

    @Test func `the scope is read where its column is drawn, and only there`() {
        let row = Samples.claudeCodeWithScope
        let drawn = AgentsSpoken.row(row, showsScope: true).label
        #expect(drawn == "Claude Code, Working for 50 min, acme-api, 14 services, 2 new · sent 3.4 MB, "
            + "Coding agent scope, 11 services allowed")
        #expect(AgentsSpoken.row(row, showsScope: false).label
            == "Claude Code, Working for 50 min, acme-api, 14 services, 2 new · sent 3.4 MB")
        #expect(!AgentsSpoken.row(row, showsScope: true).label.contains("0.25"), "the sparkline is not read")
        // A row with no scope in a card that has some reads as it is drawn.
        #expect(AgentsSpoken.row(Samples.claudeCode, showsScope: true).label
            == AgentsSpoken.row(Samples.claudeCode, showsScope: false).label)
    }

    /// A project named like a state is read as the plain reading quotes it, in its place: it cannot be heard as the
    /// state.
    @Test func `a project named like a state is read as a project`() {
        let row = AgentRow(
            id: AgentRow.Identity(1),
            kind: .agent,
            name: AgentsSamples.name("Claude Code"),
            state: AgentsSamples.plain("Working for 50 min"),
            project: AgentWords(name: "Idle 3 h", spoken: "“Idle 3 h”"),
            totals: AgentsSamples.plain("14 services, 2 new · sent 3.4 MB")
        )
        #expect(AgentsSpoken.row(row, showsScope: false).label
            == "Claude Code, Working for 50 min, “Idle 3 h”, 14 services, 2 new · sent 3.4 MB")
        let hostile = AgentRow(
            id: AgentRow.Identity(2),
            kind: .bot,
            name: AgentWords(name: "Working for 1 min", spoken: "“Working for 1 min”"),
            state: AgentsSamples.plain("Always on · 19 days")
        )
        #expect(AgentsSpoken.row(hostile, showsScope: false).label == "“Working for 1 min”, Always on · 19 days")
    }

    @Test func `a possible agent reads its name, its chip's word and what Sight saw, and nothing of an agent`() {
        #expect(AgentsSpoken.possibleAgent(Samples.aider).label
            == "aider, Possible agent, Talks to a model provider and runs other tools.")
    }

    @Test func `a compact row reads its name, project, state and what it sent`() {
        let row = AgentsSamples.row(
            1, .agent, "Claude Code", state: "Idle 14 min", project: "search-indexer", sent: "sent 1.2 MB"
        )
        #expect(AgentsSpoken.compact(row).label == "Claude Code, search-indexer, Idle 14 min, sent 1.2 MB")
        #expect(AgentsSpoken.compact(Samples.aider).label
            == "aider, Possible agent, Talks to a model provider and runs other tools.")
    }

    @Test func `a disclosure row reads its title, its summary and whether it is open`() {
        #expect(AgentsSpoken.disclosure(Samples.apps, isOpen: false) == SpokenElement(
            label: "Apps (12)", value: "5 online now · 17 services · sent 5.2 MB, Collapsed"
        ))
        #expect(AgentsSpoken.disclosure(Samples.apps, isOpen: true).value
            == "5 online now · 17 services · sent 5.2 MB, Expanded")
        // A row that does not open says nothing of being open.
        #expect(AgentsSpoken.disclosure(Samples.system, isOpen: false) == SpokenElement(
            label: "macOS", value: "12 services · sent 1.4 MB"
        ))
    }

    @Test func `an entry reads the app and what it did, and a group header its count and whether it is open`() {
        #expect(AgentsSpoken.entry(Samples.entry(1, "Safari", "8 connections · sent 2.0 MB")).label
            == "Safari, 8 connections · sent 2.0 MB")
        let group = AgentsCrowd.Group(title: "Working", count: "6 of 9", rows: [Samples.claudeCode])
        let open = SpokenElement(label: "Working", value: "6 of 9, Expanded")
        #expect(AgentsSpoken.groupHeader(group, isOpen: true) == open)
        #expect(AgentsSpoken.groupHeader(group, isOpen: false).value == "6 of 9, Collapsed")
    }

    @Test func `the unavailable card reads its title, then its detail`() {
        #expect(AgentsSpoken.unavailable(Samples.unavailable).label == "Agents aren't visible yet.")
        #expect(AgentsSpoken.unavailable(Samples.unavailableFramed).label
            == "Network visibility is off. Sight finds agents by seeing which programs talk to model providers. "
            + "Turn on network visibility to see the agents on this Mac.")
    }

    @Test func `the fixed words are the guide's`() {
        #expect(AgentsText.emptyTitle == "No agents found.")
        #expect(AgentsText.emptyDetail == "When you run one, it appears here by itself.")
        #expect(AgentsText.agents == "Agents" && AgentsText.bots == "Bots")
        #expect(AgentsText.possibleAgent == "Possible agent")
        #expect(AgentsText.pause == "Pause" && AgentsText.turnOn == "Turn on")
        #expect(AgentsText.classify == "Tell Sight what this is")
        #expect(AgentsText.showAll("46") == "Show all 46")
        #expect(AgentsText.list == "Agents and bots" && AgentsText.everythingElse == "Everything else")
        #expect(AgentsText.loading == "Loading agents")
    }
}
