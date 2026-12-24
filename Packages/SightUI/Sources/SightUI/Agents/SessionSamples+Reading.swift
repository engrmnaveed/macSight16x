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

        static let notNamed = NetworkGroup(kind: .notNamed, title: "Not named yet")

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

        /// The session's 17 addresses, this Mac's among them: the most connections first.
        static let addresses: [AgentSessionRow] = [
            row(
                "this-mac", NetworkSamples.thisMac, "This Mac", "at least 9 connections", detail: "this Mac only",
                status: .seenOnly, word: "Seen only"
            ),
        ] + [
            ("198.51.100.10", 118), ("104.16.3.35", 41), ("198.51.100.21", 13), ("198.51.100.40", 12),
            ("198.51.100.22", 7), ("198.51.100.23", 3), ("198.51.100.31", 3), ("198.51.100.32", 3), ("192.0.2.11", 1),
            ("192.0.2.12", 1), ("192.0.2.13", 1), ("192.0.2.14", 1), ("192.0.2.15", 1), ("192.0.2.16", 1),
            ("203.0.113.50", 1), ("203.0.113.77", 1),
        ].map { address, count in
            row(
                address, notNamed, address, "at least \(count) \(count == 1 ? "connection" : "connections")",
                content: .address, status: .seenOnly, word: "Seen only"
            )
        }

        /// The same session as the first release sees it: Sight looks which connections there are, so they have no name
        /// and no amount, every count is the least there were, and nothing was decided (views.md §14.9).
        static let sampled = AgentSessionPage(
            id: AgentRow.Identity(1),
            header: header,
            notReadAgain: nil,
            summary: summary([
                ("In this session ", false),
                ("Claude Code", true),
                (" talked to at least 1 service and at least 16 addresses and ran at least 212 commands.", false),
            ]),
            notice: "Sight looks every 5 seconds, so short connections can be missed.",
            timeline: timeline(
                commands: .seen(commandsSeen, total: "At least 212 commands"),
                network: .seen(
                    sightings, of: .connections, marks: [], total: "At least 1 service and at least 16 addresses"
                )
            ),
            ledger: AgentSessionLedger(
                caption: "At least 1 service and at least 16 addresses, grouped by what they are",
                rows: addresses,
                fold: AgentSessionLedger.Fold(rows: Set(addresses.dropFirst(8).map(\.id)), words: "9 more."),
                notes: [
                    AgentWords(plain: "Sight can't see the names of these addresses, or how much data moved."),
                ]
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
