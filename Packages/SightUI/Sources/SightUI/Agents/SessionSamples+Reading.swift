// SPDX-License-Identifier: Apache-2.0

import Foundation
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    extension SessionSamples {
        /// B7 as it was read at 10:02, at 10:03 when it could not be read again: it says so under its name, and
        /// nowhere that it is of now (views.md §14.8).
        static let notReadAgain = AgentSessionPage(
            id: AgentRow.Identity(1),
            header: AgentSessionHeader(
                kind: .agent,
                name: header.name,
                project: header.project,
                state: AgentWords(plain: "Working for 50 min, as of 10:02\u{202F}AM")
            ),
            notReadAgain: "Sight couldn't read this session again. This is how it was at 10:02\u{202F}AM.",
            summary: sentence,
            notice: nil,
            timeline: AgentSessionTimeline(
                span: time(9, 12) ... now,
                endsNow: false,
                caption: "9:12\u{202F}AM to 10:02\u{202F}AM",
                commands: .seen(bands, total: "212 commands"),
                network: .seen(bars, of: .data, marks: marks, total: "14 services, 2 new"),
                files: .seen([read], total: "1 sensitive read")
            ),
            ledger: ledger
        )

        // MARK: With no system extension

        /// How many connections Sight saw in each minute of the session: 45 at once as npm is asked at 9:14.
        static let sightings: [AgentSessionTimeline.Bar] = [
            3, 4, 45, 3, 4, 4, 4, 3, 3, 11, 7, 3, 3, 5, 5, 4, 5, 4, 3, 6, 6, 5, 5, 6, 4,
            5, 3, 4, 4, 4, 6, 3, 3, 5, 5, 4, 3, 6, 4, 3, 4, 5, 3, 4, 4, 5, 4, 3, 3, 1,
        ].enumerated().map { minute, count in bar(12 + minute, .exact(Int64(count))) }

        /// How many commands Sight saw begin in each five minutes: 212 in all.
        static let commandsSeen: [AgentSessionTimeline.Band] = [41, 19, 22, 25, 16, 20, 14, 14, 16, 25]
            .enumerated().map { part, count in
                AgentSessionTimeline.Band(
                    start: time(9, 12 + 5 * part), end: time(9, 17 + 5 * part), count: .known(count)
                )
            }

        static let notNamed = NetworkGroup(kind: .notNamed, title: "Not named yet")

        /// The session's 16 addresses, the most connections first, and this Mac last. The group, the status and the
        /// amount are those of a row like any other; the ledger has no column for them.
        static let addresses: [AgentSessionRow] = [
            "198.51.100.10", "104.16.3.35", "198.51.100.21", "198.51.100.40", "198.51.100.22", "198.51.100.23",
            "198.51.100.31", "198.51.100.32", "192.0.2.11", "192.0.2.12", "192.0.2.13", "192.0.2.14", "192.0.2.15",
            "192.0.2.16", "203.0.113.50", "203.0.113.77",
        ].map { address in
            row(address, notNamed, address, "not known", content: .address, status: .seenOnly, word: "Seen only")
        } + [
            row(
                "this-mac", NetworkSamples.thisMac, "This Mac", "not known", detail: "this Mac only",
                status: .seenOnly, word: "Seen only"
            ),
        ]

        /// The same session as the first release sees it: Sight looks which connections there are, so nothing says that
        /// it talked, no address has a name, an amount or a status, and every count is the least there were (views.md
        /// §14.9).
        static let sampled = AgentSessionPage(
            id: AgentRow.Identity(1),
            header: header,
            notReadAgain: nil,
            summary: summary([
                ("In this session ", false),
                ("Claude Code", true),
                (" was connected to at least 16 addresses and ran at least 212 commands.", false),
            ]),
            notice: "Sight looks every 5 seconds, so short connections can be missed.",
            timeline: timeline(
                commands: .seen(commandsSeen, total: "At least 212 commands"),
                network: .seen(sightings, of: .connections, marks: [], total: "At least 16 addresses")
            ),
            ledger: AgentSessionLedger(
                title: .connectedTo,
                caption: "At least 16 addresses",
                columns: AgentSessionLedger.Columns(category: false, status: false, amount: false),
                rows: addresses,
                fold: AgentSessionLedger.Fold(rows: Set(addresses[7 ..< 16].map(\.id)), words: "9 more."),
                notes: [
                    "Sight can't see lookups on this Mac, so it has no names for these addresses.",
                    "Sight can't see yet how much each app sends or receives.",
                ].map { AgentWords(plain: $0) }
            )
        )
    }

    #Preview("Not read again") {
        WindowPreviewFrame(scheme: .light) { SessionPreviewContent.content(SessionSamples.notReadAgain) }
    }

    #Preview("With no system extension") {
        WindowPreviewFrame(scheme: .light) { SessionPreviewContent.content(SessionSamples.sampled) }
    }

#endif
