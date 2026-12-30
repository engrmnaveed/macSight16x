// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// B9's rows as the app makes them of the sample day at 10:02 (views.md §15.2), for previews and the frame checks.
    /// They are compared with the feed's own as whole values (`NetworkSamplesTests` in `SightPresentation`), since a
    /// picture that is compared with the app may not show what the app does not say. The hosts and addresses are the
    /// copy guide's sample hosts and documentation ranges.
    enum NetworkSamples {
        /// 10:02 on the sample day, in UTC, the fixed formatter's zone (copy guide §8).
        static let now = GlanceSamples.now

        /// A row put together from its parts: a recognized service on one line, or with `form` set to `place`, a place
        /// on two.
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
        static func place(
            _ id: String,
            _ host: String,
            users: NetworkRow.Users,
            data: NetworkAmount,
            isInScope: Bool = false
        ) -> NetworkRow {
            Sample(
                id: id, group: unrecognized, title: host,
                detail: "An address Sight doesn't recognize. Owner not known.", users: users, data: data,
                form: .place, titleContent: .host, status: isInScope ? .inScope : .allowed,
                statusText: isInScope ? "In scope" : "Allowed"
            ).row
        }

        static let claudeCode = ActivityLine.Actor.agent
        /// An app, whose own agent nothing tells apart from it (M2-41).
        static let cursor = ActivityLine.Actor.other
        static let codex = ActivityLine.Actor.agent
        static let openClaw = ActivityLine.Actor.bot
        /// aider, which may be an agent and is not called one: the neutral mark.
        static let aider = ActivityLine.Actor.other

        /// The recognized services of the sample day, in the ledger's order. Sight was not running for a part of the
        /// night, so every amount is the least there was.
        static let services: [NetworkRow] = [
            Sample(
                id: "anthropic", group: modelProviders, title: "Anthropic", detail: "Anthropic",
                users: users([aider, claudeCode], "aider and Claude Code"), data: atLeast("13 MB"),
                status: .allowed, statusText: "Allowed"
            ),
            // B9: "In scope". An app with no scope, Cursor, used it too.
            Sample(
                id: "github", group: codeHosting, title: "GitHub", detail: "GitHub",
                users: users([codex, cursor, claudeCode], "Codex, Cursor, and Claude Code"), data: atLeast("28 MB"),
                status: .allowed, statusText: "Allowed"
            ),
            Sample(
                id: "npm", group: packageRegistries, title: "npm", detail: "GitHub",
                users: users([claudeCode], "Claude Code"), data: atLeast("41 MB")
            ),
            Sample(
                id: "pypi", group: packageRegistries, title: "PyPI", detail: "Python Software Foundation",
                users: users([claudeCode], "Claude Code"), data: atLeast("2.1 MB")
            ),
            Sample(
                id: "gmail", group: messaging, title: "Gmail", detail: "Google",
                users: users([openClaw, .other], "OpenClaw and Mail"), data: atLeast("14 MB"),
                status: .allowed, statusText: "Allowed"
            ),
            Sample(
                id: "telegram", group: messaging, title: "Telegram", detail: "Telegram",
                users: users([openClaw], "OpenClaw"), data: atLeast("1.4 MB")
            ),
            Sample(
                id: "toolchain-telemetry", group: analytics, title: "Toolchain telemetry", detail: "Example Toolchain",
                users: users([claudeCode], "Claude Code"), data: atLeast("10 KB"), firstSeen: newToday("9:26"),
                status: .new, statusText: "New"
            ),
            Sample(
                id: "this-mac", group: thisMac, title: "This Mac", detail: "this Mac only",
                users: users([claudeCode], "Claude Code"), data: atLeast("108 KB")
            ),
        ].map(\.row)

        /// The rows of the sample day at 10:02 that show before "Show all", in the ledger's order.
        static let rows: [NetworkRow] = services + [
            browsersRow,
            anotherAccountRow,
            stoppedRow(data: notKnown),
            place(
                "staging", "staging.acme-api.example", users: users([claudeCode], "Claude Code"),
                data: atLeast("180 KB sent"), isInScope: true
            ),
            place(
                "audio-stream", "cache.audio-stream.example", users: users([.other], "Spotify"),
                data: atLeast("100 KB sent")
            ),
        ]

        /// The one row that stands for every browser (the owner's ruling of 16 December 2026): Sight keeps how many
        /// connections a browser had and how much data moved, never what it was connected to.
        static let browsersRow = Sample(
            id: "browsers", group: browsers, title: "Not kept",
            detail: "Sight doesn't keep what browsers are connected to.",
            users: users([.other], "Safari"), data: atLeast("92 MB"), form: .place, firstSeen: "Not kept",
            status: .allowed, statusText: "Allowed"
        ).row

        /// Another account's connection: the title, then its address alone, with no program named and no account.
        static let anotherAccountRow = Sample(
            id: "another-account", group: unrecognized, title: "Another account on this Mac",
            detail: "192.0.2.17", users: users([], "Not known"), data: atLeast("12 KB sent"), form: .place,
            detailContent: .address, firstSeen: "Not known", status: .seenOnly, statusText: "Seen only"
        ).row

        /// The upload the person stopped. What it had sent is not known on the sample day, in which some of its
        /// connections may have been missed.
        static func stoppedRow(data: NetworkAmount) -> NetworkRow {
            Sample(
                id: "files-drop", group: unrecognized, title: "files.drop.example",
                detail: "An address Sight doesn't recognize. Owner not known.",
                users: users([claudeCode], "Claude Code"), data: data, form: .place, titleContent: .host,
                firstSeen: newToday("9:40"), status: .stoppedByYou, statusText: "Stopped by you"
            ).row
        }

        /// The sample day at 10:02.
        static let ledger = NetworkLedger(rows: rows)

        /// The one place of a day watched whole, whose amount is exact, which the sample day's are not.
        static let wholeRow = Sample(
            id: "whole", group: modelProviders, title: "Anthropic", detail: "Anthropic",
            users: users([claudeCode], "Claude Code"), data: size("13 MB")
        ).row

        /// A row held and waiting, which the sample day does not have at 10:02, for the checks of each status.
        static let heldRow = Sample(
            id: "held", group: unrecognized, title: "upload.example-host.example",
            detail: "An address Sight doesn't recognize. Owner not known.", users: users([claudeCode], "Claude Code"),
            data: size("1.2 MB"), form: .place, titleContent: .host, firstSeen: newToday("10:01"),
            status: .held, statusText: "Held"
        ).row

        /// One row of every group the card can have, for checking each group's symbol. "Not named yet" is a session's
        /// page's alone (views.md §14.9).
        static let kinds = NetworkLedger(rows: NetworkGroup.Kind.allCases.filter { $0 != .notNamed }.map { kind in
            Sample(
                id: "kind.\(kind)", group: group(kind, "Sample"), title: "Sample", detail: "Owner",
                users: users([.other], "A program"), data: size("1 KB")
            ).row
        })
    }

#endif
