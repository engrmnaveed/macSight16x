// SPDX-License-Identifier: Apache-2.0

import Foundation

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// The Now page on the copy guide's sample day (§8) at 10:02 as B1 draws it, and in its other states, for previews
    /// and the frame checks: hand-built values in the words `SightExplain` gives (`DemoGlanceWordsTests` holds those of
    /// the sample day's rows). Names, hosts, addresses and figures are made up for design.
    enum NowSamples {
        private typealias Words = GlanceActorsSamples

        static func row(
            _ id: UInt64,
            _ kind: GlanceActorRow.Kind,
            _ name: String,
            about: AgentWords,
            line: AgentWords?,
            places: String? = nil
        ) -> NowActorRow {
            NowActorRow(
                id: AgentRow.Identity(id),
                kind: kind,
                name: AgentWords(name: name),
                about: about,
                line: line,
                places: places.map(AgentWords.init(plain:))
            )
        }

        /// "acme-api · 50 min", the project heard in quotation marks.
        static func about(_ project: String, _ length: String) -> AgentWords {
            AgentWords(
                text: "\(project) · \(length)",
                names: [0 ..< project.unicodeScalars.count],
                spoken: "“\(project)” · \(length)"
            )
        }

        // MARK: The agents

        static let rows = [
            row(
                1, .agent, "Claude Code", about: about("acme-api", "50 min"),
                line: Words.words("Talking to ", "Anthropic", "."), places: "14 services, 2 new"
            ),
            row(
                2, .agent, "Cursor", about: about("storefront-web", "1 h 15 min"),
                line: Words.words("Talking to ", "Anthropic", "."), places: "6 services"
            ),
            row(
                5, .bot, "OpenClaw", about: Words.plain("Always on · 19 days"),
                line: Words.words("Talking to ", "Telegram", "."), places: "Today: at least 9 services"
            ),
        ]

        private static let codex = row(
            3, .agent, "Codex", about: about("infra-scripts", "1 h 57 min"),
            line: Words.words("Talking to ", "npm", "."), places: "4 services"
        )

        private static func waiting(_ row: NowActorRow) -> NowActorRow {
            NowActorRow(
                id: row.id, kind: row.kind, name: row.name, about: row.about,
                line: Words.plain("Waiting for a connection."), places: row.places
            )
        }

        // MARK: The lines

        private typealias Line = ActivitySamples

        /// B1's five.
        static let sinceLines: [ActivityLine] = [
            Line.line(25, .agent, minutesAgo: 1, [
                .name("Claude Code"), .words(" is talking to "), .name("Anthropic"), .words("."),
            ]),
            Line.line(24, .agent, minutesAgo: 4, [
                .name("Cursor"), .words(" received 4.1 MB from "), .name("GitHub"), .words("."),
            ]),
            Line.line(23, .agent, minutesAgo: 11, [
                .name("Claude Code"), .words(" sent 64 KB to "), .name("Acme staging"), .words("."),
            ]),
            Line.line(22, .agent, minutesAgo: 15, [
                .name("Cursor"), .words(" sent 240 KB to "), .name("Figma"), .words("."),
            ]),
            Line.line(21, .agent, minutesAgo: 18, [
                .name("Claude Code"), .words(" received 96 KB from "), .name("Postgres on this Mac"), .words("."),
            ]),
        ]

        /// 09:43, as the sample day has it.
        static let lastLook = GlanceSamples.now.addingTimeInterval(-19 * 60)

        static func lines(
            _ lines: [ActivityLine],
            gaps: [ActivityGapLine] = [],
            lastLook: Date? = nil
        ) -> NowLines? {
            NowLines(
                ActivityTimeline(lines: lines, now: GlanceSamples.now, depth: .glance, gaps: gaps),
                lastLook: lastLook,
                calendar: FixedRendering.formatter.calendar
            )
        }

        static let lines = lines(sinceLines, lastLook: lastLook)

        /// Activity's own sample lines from 09:14 back: a tool's first connection, whose line has a lead word and does
        /// not fit on one line in a narrow window, macOS's, a bot's, and the time Sight was not running.
        static let earlier = lines(Array(ActivitySamples.lines.dropFirst(5)), gaps: ActivitySamples.gaps)

        // MARK: The pages

        private static let quiet = GlanceStatus(
            sentence: "All quiet.", detail: "2 agents are working. Nothing new since 9:40 AM."
        )
        private static let live = GlanceStatus(sentence: "Vitals are live.", detail: nil)

        private static func page(_ status: GlanceStatus?, _ day: NowDay) -> NowPage {
            NowPage(status: status, content: .listed(day))
        }

        /// B1.
        static let calm = page(quiet, NowDay(actors: NowActorList(rows: rows), lines: lines))

        /// The first showing of the page: with no last look, the newest lines of today.
        static let firstLook = page(quiet, NowDay(actors: NowActorList(rows: rows), lines: earlier))

        static let loading = NowPage(status: nil, content: .loading(.workingNow))

        static let empty = NowPage(
            status: live,
            content: .empty("Nothing yet. Activity appears here as soon as something on your Mac goes online.")
        )

        static let unavailable = NowPage(status: live, content: .unavailable("Connections aren't visible yet."))

        /// Nobody runs, and the day has lines.
        static let noAgents = page(
            GlanceStatus(sentence: "All quiet.", detail: nil), NowDay(actors: NowActorList(rows: []), lines: earlier)
        )

        /// An agent runs, and the day has no line yet.
        static let noLines = page(
            GlanceStatus(sentence: "All quiet.", detail: "1 agent is working."),
            NowDay(actors: NowActorList(rows: [rows[0]]))
        )

        static let offline = page(
            GlanceStatus(sentence: "All quiet.", detail: "This Mac is offline. Nothing new since 9:40 AM."),
            NowDay(actors: NowActorList(rows: rows.map(waiting)), lines: earlier)
        )

        static let veryMuch = page(
            GlanceStatus(sentence: "All quiet.", detail: "9 agents are working. Nothing new since 9:40 AM."),
            NowDay(actors: NowActorList(rows: rows + [codex], more: "5 more agents and 3 bots"), lines: lines)
        )

        private static let running = [
            row(
                1, .agent, "Claude Code", about: about("acme-api", "50 min"),
                line: Words.plain("Connected to 3 addresses."), places: "At least 5 addresses"
            ),
            row(
                3, .agent, "Codex", about: about("infra-scripts", "1 h 57 min"),
                line: Words.plain("Running."), places: "At least 2 addresses"
            ),
        ]

        /// Lines of a day of looks. Their words are Activity's to say, and stand here for how long they are.
        private static let looked: [ActivityLine] = [
            Line.line(33, .agent, minutesAgo: 2, [.name("Claude Code"), .words(" was connected to 3 addresses.")]),
            Line.line(32, .other, minutesAgo: 9, [.name("Mail"), .words(" was connected to 2 addresses.")]),
            Line.line(31, .agent, minutesAgo: 132, [
                .name("Codex"), .words(" was connected to "), .name("2001:db8:85a3:12f4:9c1e:8a2e:370:7334"),
                .words("."),
            ]),
        ]

        /// A day on which connections are only looked at now and then: nothing is said of talk or of work. It has no
        /// bot: none is recognized in live mode yet.
        static let sampled = page(
            GlanceStatus(sentence: "Vitals are live.", detail: "2 agents are running."),
            NowDay(actors: NowActorList(heading: .runningNow, rows: running), lines: lines(looked))
        )

        /// The same day, read more than two minutes less far than now.
        static let behind = page(live, NowDay(
            actors: NowActorList(heading: .running, rows: running.map { row in
                NowActorRow(
                    id: row.id, kind: row.kind, name: row.name, about: row.about, line: Words.plain("Running."),
                    places: row.places
                )
            }),
            lines: lines(Array(looked.suffix(1))),
            notice: "Sight has read connections only through 8:00 AM, so any made since then may not be counted."
        ))
    }
#endif
