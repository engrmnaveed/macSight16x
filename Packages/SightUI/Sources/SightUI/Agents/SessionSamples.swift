// SPDX-License-Identifier: Apache-2.0

import Foundation
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// Claude Code's session as B7 draws it at 10:02 on the copy guide's sample day (§8), for previews and the frame
    /// checks: hand-built values, whose words a test holds to those the app makes (`SessionSamplesTests`). Names have
    /// their places from how each text is put together, never from searching it. The services, their amounts, the marks
    /// and the read are the guide's and the frame's; the slices of data, the density of commands and the six folded
    /// services are made up to add up to the day's totals (61 MB received and 3.4 MB sent, 212 commands, 14 services).
    /// Illustrative values for design only.
    enum SessionSamples {
        /// A moment of the sample day, in UTC, the fixed formatter's zone.
        static func time(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
            now.addingTimeInterval(TimeInterval((hour - 10) * 3600 + (minute - 2) * 60 + second))
        }

        /// 10:02 on the sample day.
        static let now = GlanceSamples.now

        /// A text of parts, those that are names with their places.
        static func parts(_ parts: [(text: String, isName: Bool)]) -> (text: String, names: [Range<Int>]) {
            var text = ""
            var names: [Range<Int>] = []
            for part in parts {
                let start = text.unicodeScalars.count
                text += part.text
                if part.isName {
                    names.append(start ..< text.unicodeScalars.count)
                }
            }
            return (text, names)
        }

        /// A sentence of parts, spoken as it is written.
        static func summary(_ parts: [(text: String, isName: Bool)]) -> AgentSessionSummary {
            let made = Self.parts(parts)
            return AgentSessionSummary(text: made.text, names: made.names, spoken: made.text)
        }

        // MARK: B7, at 10:02

        static let header = header(state: "Working for 50 min")

        /// The state where nothing tells whether the agent works: its connections are only looked at, or were not read
        /// as far as now.
        static let running = "Running for 50 min"

        static func header(state: String) -> AgentSessionHeader {
            AgentSessionHeader(
                kind: .agent,
                name: AgentWords(name: "Claude Code"),
                project: AgentsSamples.project("acme-api"),
                state: AgentWords(plain: state)
            )
        }

        static let sentence = summary([
            ("In this session ", false),
            ("Claude Code", true),
            (" talked to 14 services (2 new), sent 3.4 MB, received 61 MB, and ran 212 commands.", false),
        ])

        /// How densely commands ran, in B7's eight bands with the sample day's counts (views.md §14.2): 212 in all.
        static let bands: [AgentSessionTimeline.Band] = [
            (0, 5, 41), (5, 13, 28), (13, 15, 13), (15, 22, 35),
            (22, 27, 10), (27, 28.5, 12), (28.5, 44, 43), (44, 50, 30),
        ].map { start, end, count in
            AgentSessionTimeline.Band(
                start: time(9, 12).addingTimeInterval(start * 60),
                end: time(9, 12).addingTimeInterval(end * 60),
                count: .known(count)
            )
        }

        /// A minute of the session and what moved in it.
        static func bar(_ minute: Int, _ amount: AgentSessionTimeline.Bar.Amount) -> AgentSessionTimeline.Bar {
            AgentSessionTimeline.Bar(start: time(9, minute), end: time(9, minute + 1), amount: amount)
        }

        /// The minutes in which data moved, in kilobytes: 64.4 MB in all, 38 MB of it from npm at 9:14.
        static let bars: [AgentSessionTimeline.Bar] = [
            (12, 1400), (13, 2600), (14, 38000), (17, 500), (18, 1100), (20, 400), (21, 5000), (23, 300), (26, 200),
            (29, 600), (31, 8200), (35, 500), (38, 400), (45, 1200), (48, 600), (51, 900), (54, 500), (57, 800),
            (61, 1200),
        ].map { minute, kilobytes in bar(minute, .exact(Int64(kilobytes) * 1000)) }

        static let marks = [
            AgentSessionTimeline.Mark(
                notice: .new,
                time: time(9, 26),
                spoken: "New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time."
            ),
            AgentSessionTimeline.Mark(
                notice: .stopped,
                time: time(9, 40),
                spoken: "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped."
            ),
        ]

        static let read = AgentSessionTimeline.Read(
            time: time(9, 39, 55), words: AgentWords(plain: "Read your AWS credentials file")
        )

        /// What the line says while files are not watched. The guide's second sentence, "Turn on file insights to see
        /// when agents read your keys.", waits for there to be file insights to turn on.
        static let filesOff = "Sight isn't watching files."

        /// The session's timeline with lanes given, or B7's.
        static func timeline(
            commands: AgentSessionTimeline.Commands = .seen(bands, total: "212 commands"),
            network: AgentSessionTimeline.Network = .seen(bars, of: .data, marks: marks, total: "14 services, 2 new"),
            files: AgentSessionTimeline.Files = .notWatched(filesOff)
        ) -> AgentSessionTimeline {
            AgentSessionTimeline(
                span: time(9, 12) ... now,
                endsNow: true,
                caption: "9:12\u{202F}AM to now",
                commands: commands,
                network: network,
                files: files
            )
        }

        /// B7's timeline with its Files lane.
        static let watched = timeline(files: .seen([read], total: "1 sensitive read"))

        /// A row of the ledger, its name words unless it is given as a host or an address.
        static func row(
            _ id: String,
            _ group: NetworkGroup,
            _ name: String,
            _ amount: String,
            content: NetworkRow.Content = .words,
            detail: String? = nil,
            status: NetworkStatus = .inScope,
            word: String = "In scope"
        ) -> AgentSessionRow {
            AgentSessionRow(
                id: NetworkRow.Identity(id),
                group: group,
                name: NetworkSamples.cell(name, style: content == .words ? .body : .dataSmall),
                content: content,
                detail: detail.map { NetworkSamples.cell($0) },
                status: status,
                statusText: word,
                amount: amount
            )
        }

        static let documentation = NetworkGroup(kind: .documentation, title: "Documentation")
        static let ownServices = NetworkGroup(kind: .ownServices, title: "Your own services")
        static let contentDelivery = NetworkGroup(kind: .contentDelivery, title: "Content delivery")

        static let telemetry = row(
            "telemetry", NetworkSamples.analytics, "Toolchain telemetry", "sent 8.0 KB", status: .new, word: "New"
        )
        static let filesDrop = row(
            "files-drop", NetworkSamples.unrecognized, "files.drop.example", "nothing was sent", content: .host,
            status: .stoppedByYou, word: "Stopped by you"
        )

        /// The session's 14 destinations.
        static let rows: [AgentSessionRow] = [
            row("anthropic", NetworkSamples.modelProviders, "Anthropic", "received 6.2 MB"),
            row("github", NetworkSamples.codeHosting, "GitHub", "received 14 MB"),
            row("npm", NetworkSamples.packageRegistries, "npm", "received 38 MB"),
            row("pypi", NetworkSamples.packageRegistries, "PyPI", "received 2.1 MB"),
            row("crates", NetworkSamples.packageRegistries, "crates.io", "received 48 KB"),
            row("rubygems", NetworkSamples.packageRegistries, "RubyGems", "received 31 KB"),
            row("mdn", documentation, "MDN Web Docs", "received 22 KB"),
            row("read-the-docs", documentation, "Read the Docs", "received 18 KB"),
            row("acme", ownServices, "Acme staging", "received 520 KB"),
            telemetry,
            row("jsdelivr", contentDelivery, "jsDelivr", "received 12 KB"),
            row("unpkg", contentDelivery, "unpkg", "received 9.4 KB"),
            row("this-mac", NetworkSamples.thisMac, "This Mac", "received 96 KB", detail: "this Mac only"),
            filesDrop,
        ]

        /// B7's columns, which a day has whose sources name, decide and count.
        static let columns = AgentSessionLedger.Columns(category: true, status: true, amount: true)

        /// A ledger with B7's title and columns.
        static func ledger(
            caption: String?,
            _ rows: [AgentSessionRow],
            fold: AgentSessionLedger.Fold? = nil,
            notes: [String] = []
        ) -> AgentSessionLedger {
            AgentSessionLedger(
                title: .talkedTo, caption: caption, columns: columns, rows: rows, fold: fold,
                notes: notes.map { AgentWords(plain: $0) }
            )
        }

        /// B7's ledger: eight rows, and six in scope folded.
        static let ledger = ledger(
            caption: "14 services, grouped by what they are",
            rows,
            fold: AgentSessionLedger.Fold(
                rows: Set(
                    ["crates", "rubygems", "mdn", "read-the-docs", "jsdelivr", "unpkg"].map(NetworkRow.Identity.init)
                ),
                words: "6 more, all in scope."
            )
        )

        /// B7 at 10:02 as the live app has it: files are not watched.
        static let page = page(timeline: timeline())

        /// B7 at 10:02 with the read its Files lane draws.
        static let pageWatched = page(timeline: watched)

        static func page(timeline: AgentSessionTimeline?, ledger: AgentSessionLedger? = ledger) -> AgentSessionPage {
            AgentSessionPage(
                id: AgentRow.Identity(1), header: header, notReadAgain: nil, summary: sentence, notice: nil,
                timeline: timeline, ledger: ledger
            )
        }

        // MARK: What the frame does not draw

        /// A bot's day so far: no project, a span from midnight, an address that is held as the page is made, lower
        /// bounds with why they are that, a slice that is not known, and commands that cannot be watched.
        static let bot = AgentSessionPage(
            id: AgentRow.Identity(5),
            header: AgentSessionHeader(
                kind: .bot, name: AgentWords(name: "OpenClaw"), state: AgentWords(plain: "Always on · 19 days")
            ),
            notReadAgain: nil,
            summary: summary([
                ("Today in this session ", false), ("OpenClaw", true),
                (" talked to at least 2 services and at least 1 address and received at least 4.8 MB.", false),
            ]),
            notice: "Sight may have missed connections 3 times in this session.",
            timeline: AgentSessionTimeline(
                span: time(0, 0) ... now,
                endsNow: true,
                caption: "12:00\u{202F}AM to now",
                commands: .notWatched("Commands aren't being watched."),
                network: .seen(
                    [
                        AgentSessionTimeline.Bar(start: time(1, 0), end: time(1, 10), amount: .exact(900_000)),
                        AgentSessionTimeline.Bar(start: time(3, 10), end: time(3, 20), amount: .notKnown),
                        AgentSessionTimeline.Bar(start: time(6, 0), end: time(6, 10), amount: .atLeast(2_600_000)),
                        AgentSessionTimeline.Bar(start: time(8, 30), end: time(8, 40), amount: .atLeast(1_300_000)),
                    ],
                    of: .data,
                    marks: [
                        AgentSessionTimeline.Mark(
                            notice: .held,
                            time: time(10, 1, 50),
                            spoken: "Held: OpenClaw tried to send 4.0 KB to an address Sight doesn't recognize "
                                + "(198.51.100.77). Waiting for you."
                        ),
                    ],
                    total: "At least 2 services and at least 1 address"
                ),
                files: .notWatched(filesOff)
            ),
            ledger: ledger(caption: "At least 2 services and at least 1 address, grouped by what they are", [
                row("gmail", NetworkSamples.messaging, "Gmail", "received at least 3.9 MB"),
                row("telegram", NetworkSamples.messaging, "Telegram", "received at least 900 KB"),
                row(
                    "address", NetworkSamples.unrecognized, "198.51.100.77", "not known", content: .address,
                    status: .held, word: "Held"
                ),
            ])
        )
    }

    extension SessionSamples {
        /// What the page says at 10:02 of connections that were read only through 9:59.
        static let readLessFar = "Sight has read connections only through 9:59\u{202F}AM, so any made since then may "
            + "not be counted."

        /// A session at 10:02 whose connections were read only through 9:59: every figure of them is the least there
        /// may have been, and the line under the sentence says why. Its slices add up to the 23.4 MB it says, and the
        /// three not read yet are not known.
        static let behind = AgentSessionPage(
            id: AgentRow.Identity(6),
            header: header(state: running),
            notReadAgain: nil,
            summary: summary([
                ("In this session ", false),
                ("Claude Code", true),
                (
                    " talked to at least 3 services, sent at least 1.1 MB, received at least 22 MB, and ran 212 "
                        + "commands.",
                    false
                ),
            ]),
            notice: readLessFar,
            timeline: timeline(network: .seen(
                [(12, 1400), (13, 2600), (18, 1100), (21, 5000), (31, 8200), (38, 4000), (45, 1100)]
                    .map { minute, kilobytes in bar(minute, .exact(Int64(kilobytes) * 1000)) }
                    + (59 ... 61).map { bar($0, .notKnown) },
                of: .data,
                marks: [],
                total: "At least 3 services"
            )),
            ledger: ledger(caption: "At least 3 services, grouped by what they are", [
                row("anthropic", NetworkSamples.modelProviders, "Anthropic", "received at least 6.2 MB"),
                row("github", NetworkSamples.codeHosting, "GitHub", "received at least 14 MB"),
                row("pypi", NetworkSamples.packageRegistries, "PyPI", "received at least 2.1 MB"),
            ])
        )
    }

    /// A session's page as the frames draw it, for previews, the frame checks and the reference images.
    @MainActor
    enum SessionPreviewContent {
        /// The page in the content area, the part the app passes to the window, drawn whole.
        static func content(
            _ page: AgentSessionPage,
            size: CGSize = AgentsPreviewContent.first,
            showsAll: Bool = false
        ) -> some View {
            WindowContentArea { AgentSessionView(page: page, showsAll: showsAll) }
                .environment(\.agentsScrolls, false)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
                .frameProbe("content")
        }
    }

    #Preview("B7, light") {
        WindowPreviewFrame(scheme: .light) { SessionPreviewContent.content(SessionSamples.pageWatched) }
    }

    #Preview("B7, dark, files not watched") {
        WindowPreviewFrame(scheme: .dark) { SessionPreviewContent.content(SessionSamples.page) }
    }

    #Preview("X3") {
        WindowPreviewFrame(scheme: .light, increasedContrast: true) {
            SessionPreviewContent.content(SessionSamples.pageWatched)
        }
    }

    #Preview("Read less far than now") {
        WindowPreviewFrame(scheme: .light) { SessionPreviewContent.content(SessionSamples.behind) }
    }

    #Preview("A bot's day") {
        WindowPreviewFrame(scheme: .light) { SessionPreviewContent.content(SessionSamples.bot) }
    }

#endif
