// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// B9's rows as the sample day gives them at 10:02 (views.md §15.1), for previews and the frame checks. The
    /// destinations, owners, amounts and first-seen words follow the plan's table of the sample day; the second lines
    /// of the Unrecognized rows and the words of the "Not kept" row are this piece's stand-ins for what `SightExplain`
    /// will say, and the hosts and addresses are the copy guide's sample hosts and a documentation range. No name has a
    /// place set apart: the cells are made from their parts, never by searching text.
    enum NetworkSamples {
        /// 10:02 on the sample day, in UTC, the fixed formatter's zone (copy guide §8).
        static let now = GlanceSamples.now

        /// A row put together from its parts: a recognized service, one line; with `form` set to `place`, a place's two
        /// lines.
        struct Sample {
            var id: String
            var group: NetworkGroup
            var title: String
            var detail: String?
            var users: NetworkRow.Users
            var data: NetworkAmount
            var form = NetworkRow.Form.service
            var titleContent = NetworkRow.Content.words
            var detailContent = NetworkRow.Content.words
            var firstSeen = NetworkSamples.seenBefore
            var status = NetworkStatus.inScope
            var statusText = "In scope"

            var row: NetworkRow {
                NetworkRow(
                    id: NetworkRow.Identity(id), group: group, form: form,
                    title: NetworkSamples.cell(title, style: titleContent == .words ? .body : .data),
                    titleContent: titleContent,
                    detail: detail.map { NetworkSamples.cell($0, style: detailContent == .words ? .body : .dataSmall) },
                    detailContent: detailContent, users: users, data: data, firstSeen: firstSeen, status: status,
                    statusText: statusText
                )
            }
        }

        /// A cell of words, or of a host or an address, with no name set apart.
        static func cell(_ text: String, style: ActivityCellText.Style = .body) -> ActivityCellText {
            ActivityCellText(text: text, names: [], spoken: text, style: style)
        }

        static func group(_ kind: NetworkGroup.Kind, _ title: String) -> NetworkGroup {
            NetworkGroup(kind: kind, title: title)
        }

        static let modelProviders = group(.modelProviders, "Model providers")
        static let codeHosting = group(.codeHosting, "Code hosting")
        static let packageRegistries = group(.packageRegistries, "Package registries")
        static let messaging = group(.messaging, "Messaging")
        static let analytics = group(.analytics, "Analytics")
        static let thisMac = group(.thisMac, "This Mac")
        static let browsers = group(.browsers, "Browsers")
        static let unrecognized = group(.unrecognized, "Unrecognized")

        static func users(
            _ actors: [ActivityLine.Actor],
            more: Int = 0,
            isAtLeast: Bool = false,
            _ spoken: String
        ) -> NetworkRow.Users {
            NetworkRow.Users(actors: actors, more: more, isAtLeast: isAtLeast, spoken: spoken)
        }

        static func size(_ text: String) -> NetworkAmount {
            NetworkAmount(kind: .exact, text: text)
        }

        static func atLeast(_ text: String) -> NetworkAmount {
            NetworkAmount(kind: .atLeast, text: "At least \(text)")
        }

        static let notKnown = NetworkAmount(kind: .notKnown, text: "Not known")
        static let nothingSent = NetworkAmount(kind: .nothingSent, text: "Nothing sent")

        static let seenBefore = "Seen before"

        /// "New today, 9:26 AM", as the fixed formatter writes the clock (the time and its day period are held by a
        /// narrow no-break space).
        static func newToday(_ time: String) -> String {
            "New today, \(time)\u{202F}AM"
        }

        /// A calm destination Sight does not recognize, shown by its host with what it is beneath.
        static func place(_ id: String, _ host: String, users: NetworkRow.Users, data: NetworkAmount) -> NetworkRow {
            Sample(
                id: id, group: unrecognized, title: host,
                detail: "An address Sight doesn't recognize. Owner not known.", users: users, data: data,
                form: .place, titleContent: .host, status: .allowed, statusText: "Allowed"
            ).row
        }

        static let claudeCode = ActivityLine.Actor.agent
        static let cursor = ActivityLine.Actor.agent
        static let codex = ActivityLine.Actor.agent
        static let openClaw = ActivityLine.Actor.bot

        /// The recognized services of the sample day, in the ledger's order.
        static let services: [NetworkRow] = [
            Sample(
                id: "anthropic", group: modelProviders, title: "Anthropic", detail: "Anthropic, PBC",
                users: users([claudeCode, cursor], "Claude Code and Cursor"), data: size("13 MB")
            ),
            Sample(
                id: "github", group: codeHosting, title: "GitHub", detail: "GitHub, Inc.",
                users: users([claudeCode, cursor, codex], "Claude Code, Cursor and Codex"), data: size("28 MB")
            ),
            Sample(
                id: "npm", group: packageRegistries, title: "npm", detail: "npm, Inc.",
                users: users([claudeCode, cursor], "Claude Code and Cursor"), data: size("41 MB")
            ),
            Sample(
                id: "pypi", group: packageRegistries, title: "PyPI", detail: "Python Software Foundation",
                users: users([claudeCode], "Claude Code"), data: size("2.1 MB")
            ),
            Sample(
                id: "gmail", group: messaging, title: "Gmail", detail: "Google LLC",
                users: users([openClaw, .other], "OpenClaw and Mail"), data: atLeast("14 MB"),
                status: .allowed, statusText: "Allowed"
            ),
            Sample(
                id: "telegram", group: messaging, title: "Telegram", detail: "Telegram FZ-LLC",
                users: users([openClaw], "OpenClaw"), data: atLeast("1.4 MB")
            ),
            Sample(
                id: "toolchain-telemetry", group: analytics, title: "Toolchain telemetry", detail: "Example Toolchain",
                users: users([claudeCode], "Claude Code"), data: size("10 KB"), firstSeen: newToday("9:26"),
                status: .new, statusText: "New"
            ),
            Sample(
                id: "this-mac", group: thisMac, title: "This Mac", detail: "this Mac only",
                users: users([claudeCode], "Claude Code"), data: size("108 KB")
            ),
        ].map(\.row)

        /// The sample day's destinations at 10:02, in the ledger's order.
        static let rows: [NetworkRow] = services + [browsersRow] + [
            Sample(
                id: "files-drop", group: unrecognized, title: "files.drop.example",
                detail: "An address Sight doesn't recognize. Owner not known.",
                users: users([claudeCode], "Claude Code"), data: nothingSent, form: .place,
                titleContent: .host, firstSeen: newToday("9:40"), status: .stoppedByYou,
                statusText: "Stopped by you"
            ).row,
            place("team-chat", "api.team-chat.example", users: users([.system], "macOS"), data: size("120 KB")),
            anotherAccountRow,
        ]

        /// The one row that stands for every browser (the owner's ruling of 16 December 2026): Sight keeps how many
        /// connections a browser made and how much data moved, never where it connected.
        static let browsersRow = Sample(
            id: "browsers", group: browsers, title: "Not kept", detail: "Sight doesn't keep where browsers connect.",
            users: users([.other], "Safari"), data: size("42 MB"), form: .place, firstSeen: "Not kept",
            status: .allowed, statusText: "Allowed"
        ).row

        /// Another account's connection: the title, then its address alone, with no program named and no account.
        static let anotherAccountRow = Sample(
            id: "another-account", group: unrecognized, title: "Another account on this Mac",
            detail: "198.51.100.77:8443", users: users([], "Not known"), data: notKnown, form: .place,
            detailContent: .address, firstSeen: "Not known", status: .seenOnly, statusText: "Seen only"
        ).row

        /// A row held and waiting, which the sample day does not have at 10:02, for the checks of each status.
        static let heldRow = Sample(
            id: "held", group: unrecognized, title: "upload.example-host.example",
            detail: "An address Sight doesn't recognize. Owner not known.", users: users([claudeCode], "Claude Code"),
            data: size("1.2 MB"), form: .place, titleContent: .host, firstSeen: newToday("10:01"),
            status: .held, statusText: "Held"
        ).row

        /// The sample day at 10:02.
        static let ledger = NetworkLedger(rows: rows)

        /// The sample day as the feed gives it.
        static let page = NetworkPage.ledger(ledger)

        /// While this build has no source of connections (F4's first sentence alone: nothing can be turned on yet).
        static let unavailable = NetworkUnavailable(title: "Connections aren't visible yet.")

        /// F4's Unavailable as the frame words it.
        static let unavailableFramed = NetworkUnavailable(
            title: "Connections aren't visible yet.",
            detail: "Turn on network visibility to see who your Mac is talking to."
        )

        /// One row of every group, for checking each group's symbol.
        static let kinds = NetworkLedger(rows: NetworkGroup.Kind.allCases.map { kind in
            Sample(
                id: "kind.\(kind)", group: group(kind, "Sample"), title: "Sample", detail: "Owner",
                users: users([.other], "A program"), data: size("1 KB")
            ).row
        })
    }

#endif
