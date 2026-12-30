// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// A made-up day of looks with apps that agents run inside, in the Agents list, in Glance and in Network by
    /// program. No frame draws one, and the sample day has one such app alone (`AgentsSamples.marked`).
    /// `AgentInsidePagesTests` holds the words to those the app makes of such a day.
    enum AgentInsideSamples {
        // MARK: The Agents list

        /// Two sessions of Claude Code. The terminal of the second made no connection, so it has no row to mark.
        private static let agents = [
            session(1, "Running for 1 h 15 min", "storefront-web", in: "Xcode", "At least 5 addresses"),
            session(2, "Running for 50 min", "acme-api", in: "Terminal", "At least 15 addresses"),
        ]

        private static func session(
            _ id: UInt64, _ state: String, _ project: String, in app: String, _ totals: String
        ) -> AgentRow {
            AgentRow(
                id: AgentRow.Identity(id),
                kind: .agent,
                name: AgentsSamples.name("Claude Code"),
                state: AgentsSamples.plain(state),
                project: AgentsSamples.place(project, inside: app),
                totals: AgentsSamples.plain(totals)
            )
        }

        /// The three things said under such an app: an agent runs in it, it has one of its own, and both.
        static let isRunning = AgentWords(
            text: "Claude Code is running in it.", names: [0 ..< 11], spoken: "Claude Code is running in it."
        )
        static let hasOwn = AgentWords(
            text: "Cursor's own agent can't be told apart from the app.", names: [0 ..< 6],
            spoken: "Cursor's own agent can't be told apart from the app."
        )
        static let both = AgentWords(
            text: "Claude Code is running in it. Cursor's own agent can't be told apart from the app.",
            names: [0 ..< 11, 30 ..< 36],
            spoken: "Claude Code is running in it. Cursor's own agent can't be told apart from the app."
        )

        static let xcode = app(10, "Xcode", isRunning, "At least 1 address")
        static let cursor = app(11, "Cursor", hasOwn, "At least 2 addresses")
        static let cursorWithAgent = app(12, "Cursor", both, "At least 2 addresses")

        static let list = AgentsList(
            status: "2 agents are running.",
            agents: agents,
            marked: AgentsMarkedApps([xcode, cursor]),
            others: [
                AgentsGroup(
                    kind: .apps,
                    title: "Other apps (at least 3)",
                    summary: "At least 1 online now · at least 3 addresses",
                    entries: [
                        AgentsSamples.entry(20, "Mail", "At least 1 address"),
                        AgentsSamples.entry(21, "Zoom", "At least 1 address"),
                        AgentsSamples.entry(22, "Slack", "At least 1 address"),
                    ]
                ),
            ]
        )

        /// Both sentences, and an app whose name and whose agents take more room than a row has.
        static let long = AgentsMarkedApps([
            cursorWithAgent,
            app(
                13, "An editor with a name that is far longer",
                AgentWords(
                    text: "Claude Code, Codex, OpenClaw, and 2 more are running in it.",
                    names: [0 ..< 11, 13 ..< 18, 20 ..< 28],
                    spoken: "Claude Code, Codex, OpenClaw, and 2 more are running in it."
                ),
                "At least 12 services and at least 214 addresses · sent at least 1,023.4 MB"
            ),
        ])

        static func app(
            _ id: UInt64, _ name: String, _ inside: AgentWords, _ detail: String
        ) -> AgentsMarkedApps.App {
            AgentsMarkedApps.App(
                id: id, name: AgentsSamples.name(name), inside: inside, detail: AgentsSamples.plain(detail)
            )
        }

        // MARK: Glance

        /// What else is online, the apps with an agent inside first. One has a name too long for its row.
        static let online = GlanceOnline(
            line: "5 apps and macOS are also online.",
            programs: [
                GlanceOnline.Program(name: AgentsSamples.name("Xcode"), hasAgentInside: true),
                GlanceOnline.Program(name: AgentsSamples.name("Cursor"), hasAgentInside: true),
                GlanceOnline.Program(
                    name: AgentsSamples.name("An editor with a name that is far longer"), hasAgentInside: true
                ),
                GlanceOnline.Program(name: AgentsSamples.name("Slack")),
                GlanceOnline.Program(name: AgentsSamples.name("Mail")),
            ]
        )

        static let glance = GlanceActors.listed(GlanceActorList(
            rows: [GlanceActorsSamples.claudeCode, GlanceActorsSamples.openClaw], online: online, open: .online
        ))

        // MARK: Network

        /// The agent, then two apps with an agent of their own and one that an agent runs in, then the rest. The name
        /// of the second leaves the mark no room beside it.
        static let programs = NetworkPrograms(rows: [
            NetworkSamples.program(
                "claude-code", .agent, "Claude Code", title: "2 addresses",
                addresses: ["198.51.100.10", "198.51.100.21"]
            ),
            program(
                "cursor", "Cursor", title: "4 addresses",
                addresses: ["198.51.100.22", "198.51.100.23", "198.51.100.24", "198.51.100.25"],
                moreWhenClosed: "2 more addresses", notes: [mayInclude("Cursor")]
            ),
            program(
                "vscode", "Visual Studio Code", addresses: ["198.51.100.26"],
                notes: [mayInclude("Visual Studio Code")]
            ),
            program("xcode", "Xcode", addresses: ["192.0.2.26"]),
            NetworkSamples.program("mail", .other, "Mail", addresses: ["198.51.100.60"], lastSeen: "9:02\u{202F}AM"),
        ])

        private static func mayInclude(_ app: String) -> String {
            "This may include what \(app)'s own agent connected to."
        }

        private static func program(
            _ id: String, _ name: String, title: String? = nil, addresses: [String], moreWhenClosed: String? = nil,
            notes: [String] = []
        ) -> NetworkProgramRow {
            NetworkProgramRow(
                id: NetworkRow.Identity(id),
                actor: .other,
                name: NetworkSamples.named(name),
                hasAgentInside: true,
                title: title,
                lines: addresses.map { .init(text: NetworkSamples.cell($0, style: .data), content: .address) },
                linesWhenClosed: moreWhenClosed == nil ? nil : 2,
                moreWhenClosed: moreWhenClosed,
                notes: notes,
                lastSeen: "Now"
            )
        }
    }
#endif
