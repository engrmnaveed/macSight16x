// SPDX-License-Identifier: Apache-2.0

import Foundation
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The copy guide's sample day (§8) as B6 and F3 draw it at 10:02, for previews and the frame checks: hand-built
    /// values. Where the frames have a row for Cursor, an agent, the day has Claude Code's second session, which runs
    /// inside Cursor, and Cursor is an app with the mark "Agent inside" (the owner's decision of 30 December 2026,
    /// M2-41). Every name is given as the whole of a cell or as a part of one, so its place comes from how the cell is
    /// put together, never from searching the text. The sample names are the registry's or of one word, so but for a
    /// project's (`project(_:)`) the plain reading is the same text. Illustrative values for design only (copy guide
    /// §8). The apps' rows are what the app says of the day, whose night makes their figures lower bounds; the bot's
    /// and macOS's are the frames', which say no "at least".
    enum AgentsSamples {
        static func name(_ text: String) -> AgentWords {
            AgentWords(name: text)
        }

        /// A project, heard in quotation marks as the list's feed gives every project (views.md §14.1).
        static func project(_ text: String) -> AgentWords {
            AgentWords(name: text, spoken: "“\(text)”")
        }

        static func plain(_ text: String) -> AgentWords {
            AgentWords(plain: text)
        }

        /// A row of the sample day. A project is a name, and so is the app it says the agent runs inside; every other
        /// cell is figures and fixed words.
        static func row(
            _ id: UInt64,
            _ kind: AgentRow.Kind,
            _ name: String,
            state: String,
            project: String? = nil,
            inside app: String? = nil,
            totals: String? = nil,
            sent: String? = nil,
            exposure: String? = nil,
            scope: AgentScope? = nil,
            trend: AgentTrend? = nil
        ) -> AgentRow {
            AgentRow(
                id: AgentRow.Identity(id),
                kind: kind,
                name: Self.name(name),
                state: plain(state),
                project: project.map { project in
                    app.map { place(project, inside: $0) } ?? Self.project(project)
                },
                totals: totals.map(plain),
                sent: sent.map(plain),
                exposure: exposure.map(plain),
                scope: scope,
                trend: trend
            )
        }

        /// A scope's two lines: its name over how many services it allows.
        static func scope(_ name: String, _ line: String) -> AgentScope {
            AgentScope(name: plain(name), line: plain(line))
        }

        // MARK: B6, at 10:02

        static let claudeCode = row(
            1, .agent, "Claude Code", state: "Working for 50 min", project: "acme-api",
            totals: "14 services, 2 new · sent 3.4 MB", sent: "sent 3.4 MB"
        )

        /// Claude Code's second session, inside Cursor.
        static let storefront = row(
            2, .agent, "Claude Code", state: "Working for 1 h 15 min", project: "storefront-web", inside: "Cursor",
            totals: "5 services · sent 810 KB", sent: "sent 810 KB"
        )

        static let codex = row(
            3, .agent, "Codex", state: "Idle 22 min · active 1 h 35 min today", project: "infra-scripts",
            totals: "4 services · sent 210 KB", sent: "sent 210 KB"
        )

        /// The possible agent: only its name and what Sight saw.
        static let aider = row(4, .possibleAgent, "aider", state: "Talks to a model provider and runs other tools.")

        static let openClaw = row(
            5, .bot, "OpenClaw", state: "Always on · 19 days", totals: "9 services · sent 640 KB",
            sent: "sent 640 KB", exposure: "Reachable from your network"
        )

        /// The rows of B6, with the scope cells and sparklines B6 draws when a page gives them.
        static let claudeCodeWithScope = row(
            1, .agent, "Claude Code", state: "Working for 50 min", project: "acme-api",
            totals: "14 services, 2 new · sent 3.4 MB", sent: "sent 3.4 MB",
            scope: scope("Coding agent scope", "11 services allowed"),
            trend: AgentTrend(heights: [0.25, 0.44, 0.38, 0.69, 0.5, 0.75, 0.44, 0.63, 0.81, 0.56, 0.69, 0.63])
        )

        static let openClawWithScope = row(
            5, .bot, "OpenClaw", state: "Always on · 19 days", totals: "9 services · sent 640 KB",
            sent: "sent 640 KB", exposure: "Reachable from your network",
            scope: scope("Assistant bot scope", "9 services allowed"),
            trend: AgentTrend(heights: [0.19, 0.19, 0.5, 0.19, 0.19])
        )

        static let status = "2 agents are working. 1 is idle, and 1 bot is always on."

        /// The day's one app with an agent inside: a known agent runs in it, and it has one of its own.
        static let marked = AgentsMarkedApps([
            AgentInsideSamples.app(7, "Cursor", AgentInsideSamples.both, "At least 1 service · sent at least 300 KB"),
        ])

        /// The row for the rest of the apps: the day's five and another account's program, none of them online at
        /// 10:02. B6 draws "Apps (12)", five of them online, with 17 services. A browser reads connections where an app
        /// reads services (the owner's ruling of 16 December), with the browsers' line above the rows, and its places
        /// are not kept, so they are not counted.
        static let apps = AgentsGroup(
            kind: .apps,
            title: "Other apps (at least 6)",
            summary: "0 online now · at least 9 services and at least 1 address · sent at least 5.2 MB",
            note: "Sight doesn't keep what the apps on your list of browsers are connected to.",
            entries: [
                entry(1, "Safari", "At least 8 connections · sent at least 2.0 MB"),
                entry(2, "Slack", "At least 2 services · sent at least 1.5 MB"),
                entry(3, "Mail", "At least 2 services · sent at least 1.0 MB"),
                entry(4, "Xcode", "At least 3 services · sent at least 500 KB"),
                entry(5, "Spotify", "At least 2 services · sent at least 200 KB"),
                entry(6, "sync-helper", "Another account on this Mac · at least 1 connection · sent at least 12 KB"),
            ]
        )

        /// The macOS row: it has no entry to open.
        static let system = AgentsGroup(kind: .system, title: "macOS", summary: "12 services · sent 1.4 MB")

        static func entry(_ id: UInt64, _ name: String, _ detail: String) -> AgentsGroup.Entry {
            AgentsGroup.Entry(id: id, name: Self.name(name), detail: plain(detail))
        }

        /// B6 at 10:02: three agents' sessions, the possible agent last among them, one bot, the app with an agent
        /// inside, and everything else.
        static let list = AgentsList(
            status: status,
            agents: [claudeCode, storefront, codex],
            possibleAgents: [aider],
            bots: [openClaw],
            marked: marked,
            others: [apps, system]
        )

        /// B6 with the scope cells and sparklines.
        static let listWithScopes = AgentsList(
            status: status,
            agents: [
                claudeCodeWithScope,
                row(
                    2, .agent, "Claude Code", state: "Working for 1 h 15 min", project: "storefront-web",
                    inside: "Cursor", totals: "5 services · sent 810 KB",
                    scope: scope("Coding agent scope", "9 services allowed"),
                    trend: AgentTrend(heights: [0.31, 0.25, 0.38, 0.31, 0.5, 0.38, 0.81, 0.44, 0.38])
                ),
                row(
                    3, .agent, "Codex", state: "Idle 22 min · active 1 h 35 min today", project: "infra-scripts",
                    totals: "4 services · sent 210 KB",
                    scope: scope("Coding agent scope", "8 services allowed"),
                    trend: AgentTrend(heights: [0.38, 0.5, 0.31, 0.19, 0.19])
                ),
            ],
            possibleAgents: [aider],
            bots: [openClawWithScope],
            marked: marked,
            others: [apps, system]
        )

        // MARK: F3

        /// Very little: one agent in its normal place, the rows of everything else, and the closing line.
        static let veryLittle = AgentsList(
            status: "1 agent is working.",
            agents: [claudeCode],
            others: [
                AgentsGroup(
                    kind: .apps, title: "Apps (12)", summary: "5 online now · 9 services · sent 5.2 MB"
                ),
                system,
            ],
            footnote: "Bots and other agents appear here when they run."
        )

        /// Offline: the banner, two agents and a bot that was last active in the night.
        static let offline = AgentsList(
            status: "2 agents are working. 1 bot is always on.",
            agents: [claudeCode, storefront],
            bots: [
                row(
                    5, .bot, "OpenClaw", state: "Always on · 19 days", totals: "9 services · sent 640 KB",
                    sent: "sent 640 KB"
                ),
            ],
            isOffline: true
        )

        /// The words of the Unavailable state before the session seam is wired (ruling Q7).
        static let unavailable = AgentsUnavailable(title: "Agents aren't visible yet.")

        /// The Unavailable state as F3 draws it: a detail, a button's place and a note.
        static let unavailableFramed = AgentsUnavailable(
            title: "Network visibility is off.",
            detail: "Sight finds agents by seeing which programs talk to model providers. "
                + "Turn on network visibility to see the agents on this Mac.",
            note: "Vitals keep working without it."
        )

        /// A notice under a list, in the caller's words (a sample's: the real ones are the page maker's).
        static let notice = "Sight recognizes agents by a list that comes with the app. "
            + "An agent that isn't on the list isn't shown as one."

        /// Rows are listed and something cannot be seen: the list with one line under it (the lead's ruling G3).
        static let listWithNotice = AgentsList(
            status: status,
            agents: [claudeCode, storefront, codex],
            bots: [openClaw],
            marked: marked,
            others: [apps, system],
            notice: notice
        )

        /// Agents can be seen and none is running, while possible agents cannot be detected: "No agents found." with
        /// the notice under it, so the page does not claim a complete list.
        static let emptyWithNotice = AgentsList(status: "", notice: notice)

        /// A filter that keeps nothing: its field and its count stay, and the page says nothing matches.
        static let crowdNoMatch = AgentsCrowd(filter: "zzz", count: "0 of 46 agents and bots", groups: [])

        /// Very much: 28 of 46 agents and bots, the filter "claude" in force, the first of each group (F3).
        static let crowd = crowd(working: 6, idle: 22, filter: "claude")

        /// A crowded page of `working` and `idle` rows of Claude Code, one per project.
        static func crowd(
            working: Int,
            idle: Int,
            filter: String? = nil,
            notice: String? = nil,
            isOffline: Bool = false
        ) -> AgentsCrowd {
            func rows(_ count: Int, first: UInt64, state: (Int) -> String) -> [AgentRow] {
                (0 ..< count).map { place in
                    row(
                        first + UInt64(place), .agent, "Claude Code", state: state(place),
                        project: "project-\(first)-\(place)", sent: "sent \(100 + place * 7) KB"
                    )
                }
            }
            return AgentsCrowd(
                filter: filter,
                count: "\(working + idle) of 46 agents and bots",
                groups: [
                    AgentsCrowd.Group(
                        title: "Working",
                        count: "\(working) of 9",
                        rows: rows(working, first: 1000) { "Working for \(5 + $0 * 9) min" }
                    ),
                    AgentsCrowd.Group(
                        title: "Idle",
                        count: "\(idle) of 31",
                        rows: rows(idle, first: 5000) { "Idle \(14 + $0 * 3) min" }
                    ),
                ],
                notice: notice,
                isOffline: isOffline
            )
        }
    }

    /// The Agents section's parts as the frames draw them, for previews, the frame checks and the reference images.
    @MainActor
    enum AgentsPreviewContent {
        /// A size of the content area: the first window's 972 × 708.
        static let first = WindowLayout.detailSize(window: WindowLayout.firstSize)

        /// The smallest window's content area: 752 × 548.
        static let minimum = WindowLayout.detailSize(window: WindowLayout.minimumSize)

        /// The section in the content area, the part the app passes to the window, drawn whole.
        static func content(
            _ page: AgentsPage?,
            size: CGSize = first,
            actions: AgentsActions = .none,
            open: Set<AgentsGroup.Kind> = [],
            closed: Set<String> = [],
            showsAll: Bool = false
        ) -> some View {
            WindowContentArea {
                AgentsSectionView(
                    page: page,
                    actions: actions,
                    start: AgentsSectionView.Start(open: open, closed: closed, showsAll: showsAll)
                )
            }
            .environment(\.agentsScrolls, false)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .frameProbe("content")
        }

        /// Every callback the window can give, doing nothing, so the controls that need one are drawn.
        static let everything = AgentsActions(
            open: { _ in }, pause: { _ in }, classify: { _ in }, clearFilter: {}, turnOn: {}
        )
    }

    #Preview("B6, light") {
        WindowPreviewFrame(scheme: .light) { AgentsPreviewContent.content(.list(AgentsSamples.list)) }
    }

    #Preview("B6, dark") {
        WindowPreviewFrame(scheme: .dark) { AgentsPreviewContent.content(.list(AgentsSamples.list)) }
    }

    #Preview("B6 with scopes, Pause and Apps open") {
        WindowPreviewFrame(scheme: .light) {
            AgentsPreviewContent.content(
                .list(AgentsSamples.listWithScopes), actions: AgentsPreviewContent.everything, open: [.apps]
            )
        }
    }

    #Preview("F3, Loading") {
        WindowPreviewFrame(scheme: .light) { AgentsPreviewContent.content(nil) }
    }

    #Preview("F3, Unavailable") {
        WindowPreviewFrame(scheme: .light) {
            AgentsPreviewContent.content(.unavailable(AgentsSamples.unavailableFramed))
        }
    }

    #Preview("F3, Very much") {
        WindowPreviewFrame(scheme: .light) {
            AgentsPreviewContent.content(.crowd(AgentsSamples.crowd), actions: AgentsPreviewContent.everything)
        }
    }
#endif
