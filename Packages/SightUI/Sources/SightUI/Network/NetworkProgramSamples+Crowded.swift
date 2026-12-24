// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The card of a made-up day with every kind of row that shows before a list by program folds (views.md §15.9). It
    /// is not the sample day, and it is compared as that one's samples are with the page the feed makes of the day
    /// (`NetworkSamplesTests`), so a picture of it shows nothing the app would not say.
    ///
    /// The day did not name every program of one address, so every count on it says "at least". A browser's row is not
    /// here: it has no address, so it comes after every program that has one, and the list folds before it.
    extension NetworkSamples {
        /// The rows: one with more addresses than an open row lists, four that show two of theirs, one left over from
        /// a session, two with addresses of a local network, and seven with one address.
        static let crowded = NetworkPrograms(
            rows: [
                program(
                    "claude-code", claudeCode, "Claude Code", title: "At least 120 addresses",
                    addresses: (1 ... 100).map { "203.0.113.\($0)" }, moreWhenClosed: "118 more addresses",
                    moreWhenOpened: "20 more addresses", notes: ["Sight couldn't keep the address of 1 connection."]
                ),
                program(
                    "openclaw", openClaw, "OpenClaw", title: "At least 4 addresses",
                    addresses: (1 ... 4).map { "192.0.2.\($0)" }, moreWhenClosed: "2 more addresses",
                    lastSeen: "9:59\u{202F}AM"
                ),
                leftOver, onPrivateNetwork, onLocalNetwork,
            ] + alone,
            thisMac: NetworkThisMacRow(
                title: "This Mac only",
                users: ActivityCellText(
                    text: "Claude Code, Mail, and 3 more", names: [0 ..< 11, 13 ..< 17],
                    spoken: "Claude Code, Mail, and 3 more"
                ),
                spoken: "Connected to a program on this Mac: Claude Code, Mail, and 3 more.", lastSeen: "Now"
            )
        )

        /// What the last line of the card says, and what is said under it.
        static let crowdedFold = NetworkFold(words: "31 more apps.", showAll: "Show all 43")
        static let crowdedNotListed = [
            "And at least 3 more places of another account, not listed here.",
            "Some apps that were online may not be listed here.",
        ]

        /// The name says "a program", so its mark is a program's, and the agent's name in it is set apart as a name.
        private static let leftOver = NetworkProgramRow(
            id: NetworkRow.Identity("left-over"),
            actor: .other,
            name: ActivityCellText(
                text: "A program left over from Claude Code's session", names: [25 ..< 36],
                spoken: "A program left over from Claude Code's session"
            ),
            title: "At least 2 addresses",
            lines: [address("2001:db8:85a3::8a2e:370:7334"), address("198.51.100.10")],
            lastSeen: "9:31\u{202F}AM"
        )

        /// The second address is as long as one can be, so in the smallest window its words stand under it.
        static let onPrivateNetwork = NetworkProgramRow(
            id: NetworkRow.Identity("mail"),
            actor: .other,
            name: named("Mail"),
            title: "At least 3 addresses",
            lines: [
                address("192.168.1.20", "On a private network"),
                address("fd12:3456:789a:1c2a:33ff:fe44:5566:7788", "On a private network"), address("198.51.100.11"),
            ],
            lastSeen: "Now"
        )

        private static let onLocalNetwork = NetworkProgramRow(
            id: NetworkRow.Identity("music"),
            actor: .other,
            name: named("Music"),
            title: "At least 2 addresses",
            lines: [address("fe80::1c2a:33ff:fe44:5566", "On a local network"), address("198.51.100.12")],
            lastSeen: "9:20\u{202F}AM"
        )

        /// One address, which may not be the only one.
        private static let alone = ["Xcode", "Slack", "Spotify", "Calendar", "Notes", "Photos", "Reminders"]
            .enumerated().map { place, name in
                program(
                    name, .other, name, title: "At least 1 address", addresses: ["198.51.100.\(20 + place)"],
                    lastSeen: "9:0\(place)\u{202F}AM"
                )
            }

        private static func address(_ text: String, _ network: String? = nil) -> NetworkProgramRow.Line {
            NetworkProgramRow.Line(text: cell(text, style: .data), content: .address, network: network)
        }
    }

#endif
