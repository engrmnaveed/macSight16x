// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The sample day as a source with no names sees it (`--demo-sampled`), shown by program (views.md §15.9). As B9's
    /// samples, they are compared with the feed's own page as whole values (`NetworkSamplesTests`).
    extension NetworkSamples {
        /// A program's row put together from its parts, two of its addresses showing where it has more than three.
        static func program(
            _ id: String,
            _ actor: ActivityLine.Actor,
            _ name: String,
            hasAgentInside: Bool = false,
            title: String? = nil,
            addresses: [String] = [],
            moreWhenClosed: String? = nil,
            moreWhenOpened: String? = nil,
            notes: [String] = [],
            lastSeen: String = "Now"
        ) -> NetworkProgramRow {
            NetworkProgramRow(
                id: NetworkRow.Identity(id),
                actor: actor,
                name: named(name),
                hasAgentInside: hasAgentInside,
                title: title,
                lines: addresses.map { .init(text: cell($0, style: .data), content: .address) },
                linesWhenClosed: moreWhenClosed == nil ? nil : 2,
                moreWhenClosed: moreWhenClosed,
                moreWhenOpened: moreWhenOpened,
                notes: notes,
                lastSeen: lastSeen
            )
        }

        /// A program's name alone, set apart as a name is in a sentence.
        static func named(_ name: String) -> ActivityCellText {
            ActivityCellText(text: name, names: [0 ..< name.unicodeScalars.count], spoken: name)
        }

        /// The programs of the sample day at 10:02: the agents and the bot, then the possible agent, then the app with
        /// an agent inside, then the rest.
        static let programs = NetworkPrograms(
            rows: [
                program(
                    "claude-code", claudeCode, "Claude Code", title: "15 addresses",
                    addresses: [
                        "198.51.100.10", "198.51.100.21", "198.51.100.40", "198.51.100.22", "198.51.100.23",
                        "203.0.113.77", "192.0.2.16", "192.0.2.15", "192.0.2.14", "192.0.2.13", "192.0.2.12",
                        "192.0.2.11", "198.51.100.32", "198.51.100.31", "104.16.3.35",
                    ],
                    moreWhenClosed: "13 more addresses"
                ),
                program(
                    "openclaw", openClaw, "OpenClaw", title: "9 addresses",
                    addresses: [
                        "198.51.100.70", "198.51.100.60", "192.0.2.17", "192.0.2.16", "192.0.2.15", "192.0.2.14",
                        "192.0.2.13", "192.0.2.12", "192.0.2.11",
                    ],
                    moreWhenClosed: "7 more addresses"
                ),
                program(
                    "codex", codex, "Codex", title: "4 addresses",
                    addresses: ["198.51.100.21", "192.0.2.13", "192.0.2.12", "192.0.2.11"],
                    moreWhenClosed: "2 more addresses", lastSeen: "9:39\u{202F}AM"
                ),
                program("aider", aider, "aider", addresses: ["198.51.100.10"], lastSeen: "8:38\u{202F}AM"),
                program(
                    "cursor", cursor, "Cursor", hasAgentInside: true, addresses: ["198.51.100.21"],
                    notes: ["This may include what Cursor's own agent connected to."], lastSeen: "9:58\u{202F}AM"
                ),
                program(
                    "xcode", .other, "Xcode", title: "3 addresses",
                    addresses: ["192.0.2.26", "192.0.2.25", "192.0.2.24"], lastSeen: "8:43\u{202F}AM"
                ),
                program(
                    "mail", .other, "Mail", title: "2 addresses", addresses: ["198.51.100.60", "192.0.2.21"],
                    lastSeen: "9:02\u{202F}AM"
                ),
                program(
                    "slack", .other, "Slack", title: "2 addresses", addresses: ["192.0.2.20", "192.0.2.19"],
                    lastSeen: "9:05\u{202F}AM"
                ),
                program(
                    "spotify", .other, "Spotify", title: "2 addresses", addresses: ["192.0.2.23", "192.0.2.22"],
                    lastSeen: "9:15\u{202F}AM"
                ),
                program(
                    "safari", .other, "Safari", title: "Not kept",
                    notes: ["Sight doesn't keep what browsers are connected to."], lastSeen: "9:30\u{202F}AM"
                ),
            ],
            thisMac: NetworkThisMacRow(
                title: "This Mac only", users: named("Claude Code"),
                spoken: "Connected to a program on this Mac: Claude Code.", lastSeen: "9:58\u{202F}AM"
            )
        )

        /// The sample day at 10:02 as the sampling provider sees it.
        static let sampledDay = NetworkPage.list(NetworkList(
            headline: "Sight saw this Mac connected to 26 different addresses today.",
            notes: [
                "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM, so any connections made then may not be "
                    + "counted.",
                "Sight looks every 5 seconds, so short connections can be missed.",
                "Sight can't see lookups on this Mac, so it has no names for these addresses.",
                "Sight can't see yet how much each app sends or receives.",
                "Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't "
                    + "counted.",
            ],
            card: .byProgram(programs),
            covers: .yourProcesses
        ))
    }

#endif
