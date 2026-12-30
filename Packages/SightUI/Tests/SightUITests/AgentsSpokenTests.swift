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
            label: "Claude Code, Working for 50 min, “acme-api”, 14 services, 2 new · sent 3.4 MB"
        ))
        #expect(AgentsSpoken.row(Samples.codex, showsScope: false).label
            == "Codex, Idle 22 min · active 1 h 35 min today, “infra-scripts”, 4 services · sent 210 KB")
    }

    /// The sample day's session in storefront-web and the app around it (the owner's decision of 30 December 2026,
    /// M2-41): the agent has a row of its own, and Cursor is an app with the mark.
    @Test func `the session inside Cursor is Claude Code's row, and Cursor is read as an app with an agent inside`() {
        #expect(Samples.list.agents.map { AgentsSpoken.row($0, showsScope: false).label }.dropFirst().first
            == "Claude Code, Working for 1 h 15 min, “storefront-web” · Inside Cursor, 5 services · sent 810 KB")
        #expect(Samples.list.marked?.apps.map { AgentsSpoken.markedApp($0).label } == [
            "Cursor, Agent inside, Claude Code is running in it. Cursor's own agent can't be told apart from the app., "
                + "At least 1 service · sent at least 300 KB",
        ])
        #expect(Samples.list.others.map(\.title) == ["Other apps (at least 6)", "macOS"])
    }

    /// Two sessions of one agent are told apart by where each works, and the help tag has it whole where it is cut.
    @Test func `the app an agent runs inside is read with its project, in every form of the row`() {
        #expect(AgentsSpoken.row(Samples.inXcode, showsScope: false).label
            == "Claude Code, Working for 1 h 15 min, “storefront-web” · Inside Xcode, 6 services · sent 1.1 MB")
        #expect(AgentsSpoken.compact(Samples.inXcode).label
            == "Claude Code, “storefront-web” · Inside Xcode, Working for 1 h 15 min, sent 1.1 MB")
        #expect(AgentsSpoken.help(Samples.inXcode) == "Claude Code, “storefront-web” · Inside Xcode")
    }

    @Test func `a bot's row ends with its exposure, in words`() {
        #expect(AgentsSpoken.row(Samples.openClaw, showsScope: false).label
            == "OpenClaw, Always on · 19 days, 9 services · sent 640 KB, Reachable from your network")
    }

    /// The compact row of the crowded form counts no connections, so it has no need of the reason.
    @Test func `why a row counts no places is read after its count, and in the list alone`() {
        let why = "Sight treats Example Browser as a browser and doesn't keep what it's connected to."
        #expect(AgentsSpoken.row(Samples.browserAgent, showsScope: false).label
            == "Example Browser, Working for 12 min, “search-indexer”, 8 connections · sent 2.0 MB, \(why)")
        #expect(AgentsSpoken.row(Samples.browserBot, showsScope: false).label
            == "Example Browser, Always on · 19 days, 8 connections · sent 2.0 MB, \(why), Reachable from your network")
        #expect(AgentsSpoken.compact(Samples.browserAgent).label
            == "Example Browser, “search-indexer”, Working for 12 min, sent 2.0 MB")
    }

    @Test func `the scope is read where its column is drawn, and only there`() {
        let row = Samples.claudeCodeWithScope
        let drawn = AgentsSpoken.row(row, showsScope: true).label
        #expect(drawn == "Claude Code, Working for 50 min, “acme-api”, 14 services, 2 new · sent 3.4 MB, "
            + "Coding agent scope, 11 services allowed")
        #expect(AgentsSpoken.row(row, showsScope: false).label
            == "Claude Code, Working for 50 min, “acme-api”, 14 services, 2 new · sent 3.4 MB")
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

    /// A cut name can be the only thing that tells two rows apart: the help tag of a row (and of an app's entry) is the
    /// whole plain reading of its name and project, never the styled one, the same words VoiceOver gets, as Activity's
    /// cut Host has (the lead's close-out, P3). The view gives it as `Text(verbatim:)`, which the source scan holds.
    @Test func `a row's help tag is its names whole, and tells two cut names apart`() {
        func row(_ name: String, project: String? = nil, kind: AgentRow.Kind = .agent) -> AgentRow {
            AgentRow(
                id: AgentRow.Identity(1),
                kind: kind,
                name: AgentsSamples.name(name),
                project: project.map(AgentsSamples.project)
            )
        }
        let second = AgentsSpoken.help(row("acme-platform-billing-service-v2", project: "storefront-web"))
        let third = AgentsSpoken.help(row("acme-platform-billing-service-v3", project: "storefront-web"))
        #expect(second == "acme-platform-billing-service-v2, “storefront-web”")
        #expect(third == "acme-platform-billing-service-v3, “storefront-web”" && second != third)
        let alone = AgentsSpoken.help(row("acme-platform-billing-service-v2"))
        #expect(alone == "acme-platform-billing-service-v2")
        let quoted = AgentRow(
            id: AgentRow.Identity(2),
            kind: .bot,
            name: AgentWords(name: "Idle 3 h", spoken: "“Idle 3 h”"),
            project: AgentWords(name: "Zed Bob", spoken: "“Zed Bob”")
        )
        #expect(AgentsSpoken.help(quoted) == "“Idle 3 h”, “Zed Bob”", "the plain reading, which quotes a name")
        #expect(AgentsSpoken.help(Samples.aider) == "aider")
        let entry = Samples.entry(1, "Safari", "8 connections · sent 2.0 MB")
        #expect(AgentsSpoken.help(entry) == "Safari")
    }

    @Test func `a possible agent reads its name, its chip's word and what Sight saw, and nothing of an agent`() {
        #expect(AgentsSpoken.possibleAgent(Samples.aider).label
            == "aider, Possible agent, Talks to a model provider and runs other tools.")
    }

    @Test func `a compact row reads its name, project, state and what it sent`() {
        let row = AgentsSamples.row(
            1, .agent, "Claude Code", state: "Idle 14 min", project: "search-indexer", sent: "sent 1.2 MB"
        )
        #expect(AgentsSpoken.compact(row).label == "Claude Code, “search-indexer”, Idle 14 min, sent 1.2 MB")
        #expect(AgentsSpoken.compact(Samples.aider).label
            == "aider, Possible agent, Talks to a model provider and runs other tools.")
    }

    @Test func `a disclosure row reads its title, its summary and whether it is open`() {
        #expect(AgentsSpoken.disclosure(Samples.apps, isOpen: false) == SpokenElement(
            label: "Other apps (at least 6)",
            value: "0 online now · at least 9 services and at least 1 address · sent at least 5.2 MB, Collapsed"
        ))
        #expect(AgentsSpoken.disclosure(Samples.apps, isOpen: true).value
            == "0 online now · at least 9 services and at least 1 address · sent at least 5.2 MB, Expanded")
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
