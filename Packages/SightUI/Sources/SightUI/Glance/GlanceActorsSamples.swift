// SPDX-License-Identifier: Apache-2.0

import Foundation

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// What stands under Glance's strip on the copy guide's sample day (§8) at 10:02, and in the states of F1, for
    /// previews and the frame checks: hand-built values in the words `SightExplain` gives (`DemoGlanceWordsTests` holds
    /// those of the sample day). Names, hosts, addresses and figures are made up for design.
    enum GlanceActorsSamples {
        static func name(_ text: String) -> AgentWords {
            AgentWords(name: text)
        }

        /// A project, heard in quotation marks, as in the Agents list.
        static func project(_ text: String) -> AgentWords {
            AgentWords(name: text, spoken: "“\(text)”")
        }

        static func plain(_ text: String) -> AgentWords {
            AgentWords(plain: text)
        }

        /// Words around one name: "Talking to Anthropic".
        static func words(_ lead: String, _ name: String, _ rest: String = "") -> AgentWords {
            let start = lead.unicodeScalars.count
            return AgentWords(
                text: lead + name + rest,
                names: [start ..< start + name.unicodeScalars.count],
                spoken: lead + name + rest
            )
        }

        /// The words of the button that opens a row: "Show what Claude Code is talking to".
        static func opens(_ name: String, was: Bool = false, in project: String? = nil) -> GlanceActorRow.Disclosure {
            let rest = "\(name) \(was ? "was" : "is") talking to" + (project.map { " in \($0)" } ?? "")
            return GlanceActorRow.Disclosure(show: plain("Show what \(rest)"), hide: plain("Hide what \(rest)"))
        }

        /// The words of that button on a day of looks: "Show what Claude Code was connected to".
        static func connected(_ name: String) -> GlanceActorRow.Disclosure {
            let rest = "\(name) was connected to"
            return GlanceActorRow.Disclosure(show: plain("Show what \(rest)"), hide: plain("Hide what \(rest)"))
        }

        static func row(
            _ id: UInt64,
            _ kind: GlanceActorRow.Kind,
            _ name: String,
            project: String? = nil,
            line: AgentWords,
            opens: GlanceActorRow.Disclosure? = nil
        ) -> GlanceActorRow {
            GlanceActorRow(
                id: AgentRow.Identity(id),
                kind: kind,
                name: Self.name(name),
                project: project.map(Self.project),
                line: line,
                opens: opens ?? Self.opens(name)
            )
        }

        // MARK: Places

        static func service(
            _ name: String,
            _ host: String,
            _ received: String,
            _ sent: String,
            content: NetworkRow.Content = .host
        ) -> GlancePlaceRow {
            GlancePlaceRow(
                title: cell(name),
                detail: cell(host, style: .dataSmall),
                detailContent: content,
                received: received,
                sent: sent,
                spokenAmounts: "received \(received) and sent \(sent)"
            )
        }

        static func cell(_ text: String, style: ActivityCellText.Style = .body) -> ActivityCellText {
            ActivityCellText(text: text, names: [0 ..< text.unicodeScalars.count], spoken: text, style: style)
        }

        static func plainCell(_ text: String) -> ActivityCellText {
            ActivityCellText(text: text, names: [], spoken: text, style: .caption)
        }

        /// Claude Code's, at 10:02.
        static let claudeCodePlaces = GlancePlaces(
            rows: [
                service("npm", "registry.npmjs.org", "38 MB", "120 KB"),
                service("GitHub", "github.com and 2 more", "14 MB", "2.1 MB"),
                service("Anthropic", "api.anthropic.com", "6.2 MB", "940 KB"),
            ],
            more: "11 more services in Agents"
        )

        /// Three with hosts short enough to stand on one line each, as A3 draws a place. No host of Anthropic's is.
        static let shortPlaces = GlancePlaces(
            rows: [
                service("npm", "npmjs.org", "38 MB", "120 KB"),
                service("GitHub", "github.com", "14 MB", "2.1 MB"),
                service("PyPI", "pypi.org", "6.2 MB", "940 KB"),
            ],
            more: "11 more services in Agents"
        )

        /// OpenClaw's, a session older than today, with a host Sight does not recognize.
        static let openClawPlaces = GlancePlaces(
            rows: [
                service("Gmail", "gmail.googleapis.com", "at least 3.0 MB", "at least 200 KB"),
                service("Telegram", "api.telegram.org", "at least 1.1 MB", "at least 320 KB"),
                GlancePlaceRow(
                    title: cell("api.weather-feed.example", style: .data),
                    titleContent: .host,
                    detail: plainCell("Not recognized"),
                    received: "at least 640 KB",
                    sent: "at least 12 KB",
                    spokenAmounts: "received at least 640 KB and sent at least 12 KB"
                ),
            ],
            more: "At least 6 more services in Agents",
            period: "Today"
        )

        // MARK: The day at 10:02

        private static let talking = words("Talking to ", "Anthropic")
        /// A session of Claude Code's beside another of its own, whose button says which of them it opens.
        private static func claudeCode(_ id: UInt64, in project: String, line: AgentWords, was: Bool = false)
            -> GlanceActorRow
        {
            row(
                id, .agent, "Claude Code", project: project, line: line,
                opens: opens("Claude Code", was: was, in: project)
            )
        }

        /// Claude Code with the one session in the list.
        static let claudeCode = row(1, .agent, "Claude Code", project: "acme-api", line: talking)
        static let openClaw = row(5, .bot, "OpenClaw", line: plain("Always on · 19 days"))
        static let codex = row(3, .agent, "Codex", project: "infra-scripts", line: plain("Idle 22 min"))

        /// The day's four. Where A3 has Cursor there is Claude Code's session in storefront-web: Cursor is an app, and
        /// has no row here (the owner's decision of 30 December 2026, M2-41).
        static let rows = [
            claudeCode(1, in: "acme-api", line: talking), claudeCode(2, in: "storefront-web", line: talking), openClaw,
            codex,
        ]

        /// Five apps, one of them of another account, as A3's line has it: the sample day has none online at 10:02.
        static let online = GlanceOnline(
            line: "5 apps and macOS are also online.",
            programs: [
                GlanceOnline.Program(name: name("Safari")),
                GlanceOnline.Program(name: name("Slack")),
                GlanceOnline.Program(name: name("Mail")),
                GlanceOnline.Program(name: name("Zoom")),
                GlanceOnline.Program(name: name("Slack"), detail: "Another account on this Mac"),
            ]
        )

        static func list(online: GlanceOnline? = online, open: GlanceActorList.Opened? = nil) -> GlanceActors {
            .listed(GlanceActorList(rows: rows, online: online, open: open))
        }

        static let atTenOhTwo = list(online: nil)
        static let withApps = list()
        static let claudeCodeOpen = list(open: .row(claudeCode.id, claudeCodePlaces))
        static let shortOpen = list(open: .row(claudeCode.id, shortPlaces))
        static let openClawOpen = list(open: .row(openClaw.id, openClawPlaces))
        static let onlineOpen = list(open: .online)

        // MARK: F1

        static let empty = GlanceActors.empty(
            "Nothing yet. Activity appears here as soon as something on your Mac goes online."
        )

        static let unavailable = GlanceActors.unavailable("Connections aren't visible yet.")

        static let veryLittle = GlanceActors.listed(GlanceActorList(
            rows: [claudeCode],
            online: GlanceOnline(line: "macOS is also online.")
        ))

        static let veryMuch = GlanceActors.listed(GlanceActorList(
            rows: [
                claudeCode(1, in: "acme-api", line: talking),
                claudeCode(2, in: "billing-service", line: words("Talking to ", "GitHub")),
                claudeCode(3, in: "storefront-web", line: words("Talking to ", "GitHub")),
                row(4, .agent, "Codex", project: "infra-scripts", line: words("Talking to ", "npm")),
            ],
            more: "5 more agents and 3 bots",
            online: GlanceOnline(
                line: "38 apps and macOS are also online.",
                programs: (1 ... 38).map { GlanceOnline.Program(name: name("App \($0)")) }
            )
        ))

        static let offline = GlanceActors.listed(GlanceActorList(rows: [
            claudeCode(1, in: "acme-api", line: plain("Waiting for a connection"), was: true),
            claudeCode(2, in: "storefront-web", line: plain("Waiting for a connection"), was: true),
            row(5, .bot, "OpenClaw", line: plain("Waiting for a connection"), opens: opens("OpenClaw", was: true)),
            row(
                3, .agent, "Codex", project: "infra-scripts", line: plain("Idle 22 min"),
                opens: opens("Codex", was: true)
            ),
        ]))

        /// A day of looks whose connections were read more than two minutes less far than now. (On a day that has names
        /// the header then says that it can't tell if all is quiet.)
        static let behind = GlanceActors.listed(GlanceActorList(
            heading: .running,
            rows: [
                row(
                    1, .agent, "Claude Code", project: "acme-api", line: plain("Running for 50 min"),
                    opens: connected("Claude Code")
                ),
                row(
                    3, .agent, "Codex", project: "infra-scripts", line: plain("Running for 1 h 57 min"),
                    opens: connected("Codex")
                ),
            ],
            notice: "Sight has read connections only through 08:00, so any made since then may not be counted."
        ))

        /// A day on which connections are only looked at now and then: addresses with no name, no amounts, and nothing
        /// said of talk or work. `GlanceSampledTests` holds that the words come out so. It has no bot: none is
        /// recognized in live mode yet.
        static let sampled = GlanceActors.listed(GlanceActorList(
            heading: .runningNow,
            rows: [
                row(
                    1, .agent, "Claude Code", project: "acme-api", line: plain("Connected to 3 addresses"),
                    opens: connected("Claude Code")
                ),
                row(
                    3, .agent, "Codex", project: "infra-scripts", line: plain("Running for 1 h 57 min"),
                    opens: connected("Codex")
                ),
            ],
            online: GlanceOnline(
                line: "At least 3 apps and macOS are also online.",
                programs: ["Safari", "Slack", "Mail"].map { GlanceOnline.Program(name: name($0)) }
            ),
            open: .row(claudeCode.id, sampledPlaces)
        ))

        static let sampledPlaces = GlancePlaces(
            rows: ["198.51.100.10", "2001:db8:85a3:12f4:9c1e:8a2e:370:7334", "198.51.100.12"].map { address in
                GlancePlaceRow(
                    title: cell(address, style: .data),
                    titleContent: .address,
                    spokenAmounts: nil
                )
            },
            more: "At least 2 more addresses in Agents",
            period: "Today"
        )
    }
#endif
