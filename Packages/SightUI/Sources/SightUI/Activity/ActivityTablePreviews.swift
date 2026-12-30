// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SwiftUI

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// Rows as the sample day gives B4's connection rows at 10:02 (views.md §13.7's table), for previews and the frame
    /// checks. Each cell is put together from its parts, so a name's place comes from how the cell is made, never from
    /// searching its text. The names are the registry's or of one word, so the plain reading is the same text.
    enum ActivityTableSamples {
        /// A cell put together from its parts.
        static func cell(_ parts: [ActivitySamples.Part], style: ActivityCellText.Style = .body) -> ActivityCellText {
            var text = ""
            var names: [Range<Int>] = []
            for part in parts {
                switch part {
                case let .words(words), let .lead(words, _):
                    text += words
                case let .name(name):
                    let start = text.unicodeScalars.count
                    text += name
                    names.append(start ..< text.unicodeScalars.count)
                }
            }
            return ActivityCellText(text: text, names: names, spoken: text, style: style)
        }

        /// A sample row's parts, `secondsAgo` before the sample's 10:02.
        struct Sample {
            let id: UInt64
            let actor: ActivityLine.Actor
            let secondsAgo: Double
            var notice: ActivityLine.Notice?
            let who: String
            let what: [ActivitySamples.Part]
            let destination: [ActivitySamples.Part]
            let host: [ActivitySamples.Part]?
            let sent: ActivityAmount
            let received: ActivityAmount
            let verdict: ActivityTableRow.Verdict
            let verdictText: String
            /// The detail strip's sentence: the burst's own sentence at 1×.
            let sentence: [ActivitySamples.Part]
            /// The project after the actor in the strip's Who, if its session's start is known.
            var project: String?
            /// The strip's Tool, or `nil` for the actor's own program.
            var tool: [ActivitySamples.Part]?
            /// The strip's First seen, or `nil` for an event that is not a connection.
            var firstSeen: String?
            /// The strip's Port, or `nil` where the port is not known.
            var port: String?
            /// The strip's Account, or `nil` for the person's own.
            var account: [ActivitySamples.Part]?

            var row: ActivityTableRow {
                ActivityTableRow(
                    id: ActivityLine.Identity(id),
                    actor: actor,
                    time: ActivitySamples.now.addingTimeInterval(-secondsAgo),
                    notice: notice,
                    who: cell([.name(who)]),
                    what: cell(what),
                    destination: cell(destination),
                    destinationDetail: host.map { cell($0, style: .dataSmall) },
                    sent: sent,
                    received: received,
                    verdict: verdict,
                    verdictText: verdictText,
                    detail: detail
                )
            }

            /// The strip's words, as `DetailFields` gives the sample day's.
            var detail: ActivityDetail {
                ActivityDetail(
                    sentence: ActivitySamples.line(id, actor, minutesAgo: secondsAgo / 60, sentence),
                    who: cell([.name(who)] + (project.map { [.words(" · "), .name($0)] } ?? [])),
                    account: account.map { cell($0) },
                    tool: tool.map { cell($0) },
                    host: host.map { cell($0, style: .data) },
                    port: port,
                    firstSeen: firstSeen
                )
            }
        }

        /// What an event that is not a connection holds in Destination, Sent and Received (B4: "—").
        static let dash = "\u{2014}"

        /// The amount cell of an event that is not a connection.
        static let noAmount = ActivityAmount(kind: .noValue, text: dash, bytes: nil)

        /// The event rows B4 draws, as the sample day gives them at 10:02: the session start at 09:12:00 (the day's
        /// Claude Code process started then; B4 has 09:12:20) and the read of the credentials file at 09:39:55. Each is
        /// the words `SightExplain` makes (`EventRow`), put together from parts.
        ///
        /// These words are the feed's: `ActivityEventRowFeedTests`' "the feed's strings for the rows the references
        /// draw" (`SightPresentation`) pins what the feed makes for these rows and `anotherAccount`, field by field.
        /// When it changes, change these, record the `activity-4x-events*` and `activity-4x-other-account*`
        /// references again, and say so in views.md §13.12.
        static let events: [ActivityTableRow] = [
            Sample(
                id: 41, actor: .agent, secondsAgo: 1325, who: "Claude Code",
                what: [.words("Read your AWS credentials file")],
                destination: [.words(dash)], host: nil,
                sent: noAmount, received: noAmount,
                verdict: .notAConnection, verdictText: "Not a connection",
                sentence: [.name("Claude Code"), .words(" read your AWS credentials file.")]
            ).row,
            Sample(
                id: 40, actor: .agent, secondsAgo: 3000, who: "Claude Code",
                what: [.words("Started working in "), .name("acme-api")],
                destination: [.words(dash)], host: nil,
                sent: noAmount, received: noAmount,
                verdict: .notAConnection, verdictText: "Not a connection",
                sentence: [.name("Claude Code"), .words(" started working in "), .name("acme-api"), .words(".")],
                project: "acme-api"
            ).row,
        ]

        /// Another account's program, as the sample day gives it: its address and no site name, said to be another
        /// account's in the row, in its strip and in its sentence, and "Seen only", since the person's policy decides
        /// nothing for it (decision 62). Nothing is said of a first contact: First seen reads "Not known". Its words
        /// are the feed's, pinned as `events` says.
        static let anotherAccount: ActivityTableRow = Sample(
            id: 42, actor: .other, secondsAgo: 830, who: "sync-helper",
            what: [.words("Exchanged data with an address")],
            destination: [.words("Another account on this Mac")], host: [.name("192.0.2.17")],
            sent: size("12 KB", 12000), received: size("48 KB", 48000),
            verdict: .notDecided, verdictText: "Seen only",
            sentence: [
                .name("sync-helper"),
                .words(", in another account on this Mac, sent 12 KB to 192.0.2.17 and received 48 KB."),
            ],
            firstSeen: notKnown.text, port: "443", account: [.words("Another account on this Mac")]
        ).row

        /// "Seen before", the strip's First seen for a destination the actor reached before.
        static let seenBefore = "Seen before"

        /// The strip's First seen for a first contact at a clock time, as the fixed formatter writes it.
        static func newFirstSeen(_ time: String) -> String {
            "New · first seen \(time)\u{202F}AM"
        }

        static func size(_ text: String, _ bytes: UInt64) -> ActivityAmount {
            ActivityAmount(kind: .exact, text: text, bytes: bytes)
        }

        static let notKnown = ActivityAmount(kind: .notKnown, text: "Not known", bytes: nil)
        static let notKnownYet = ActivityAmount(kind: .notKnownYet, text: "Not known yet", bytes: nil)

        /// B4's connection rows as the sample day gives them, newest first, each with its detail strip.
        static let rows: [ActivityTableRow] = [
            Sample(
                id: 16, actor: .agent, secondsAgo: 48, who: "Claude Code",
                what: [.words("Talking to "), .name("Anthropic")],
                destination: [.name("Anthropic")], host: [.name("api.anthropic.com")],
                sent: notKnownYet, received: notKnownYet,
                verdict: .inScope, verdictText: "In scope",
                sentence: [.name("Claude Code"), .words(" is talking to "), .name("Anthropic"), .words(".")],
                project: "acme-api", firstSeen: seenBefore
            ).row,
            // B4: an agent's row, in scope, in storefront-web. Cursor is an app (M2-41), with no scope and no project.
            Sample(
                id: 15, actor: .other, secondsAgo: 200, who: "Cursor",
                what: [.words("Received data from "), .name("GitHub")],
                destination: [.name("GitHub")], host: [.name("github.com")],
                sent: size("4.0 KB", 4000), received: size("4.1 MB", 4_100_000),
                verdict: .allowed, verdictText: "Allowed",
                sentence: [.name("Cursor"), .words(" received 4.1 MB from "), .name("GitHub"), .words(".")],
                firstSeen: seenBefore
            ).row,
            Sample(
                id: 14, actor: .agent, secondsAgo: 1313, notice: .stopped, who: "Claude Code",
                what: [.words("Tried to send 1.2 MB, kept stopped by you")],
                destination: [.words("Not recognized")], host: [.name("files.drop.example")],
                sent: size("0 of 1.2 MB", 0), received: size("0 bytes", 0),
                verdict: .stoppedByYou, verdictText: "Stopped by you",
                sentence: [
                    .lead("Stopped:", .stopped), .name("Claude Code"), .words(" tried to send 1.2 MB to "),
                    .name("files.drop.example"), .words(". You kept it stopped."),
                ],
                project: "acme-api", tool: [.name("curl")], firstSeen: newFirstSeen("9:40")
            ).row,
            Sample(
                id: 13, actor: .agent, secondsAgo: 1842, who: "Claude Code",
                what: [.words("Sent data to "), .name("GitHub")],
                destination: [.name("GitHub")], host: [.name("api.github.com")],
                sent: size("2.1 MB", 2_100_000), received: size("38 KB", 38000),
                verdict: .inScope, verdictText: "In scope",
                sentence: [.name("Claude Code"), .words(" sent 2.1 MB to "), .name("GitHub"), .words(".")],
                project: "acme-api", firstSeen: seenBefore
            ).row,
            Sample(
                id: 12, actor: .agent, secondsAgo: 2157, notice: .new, who: "Claude Code",
                what: [.words("A tool it ran ("), .name("npx"), .words(") made first contact")],
                destination: [.name("Toolchain telemetry")], host: [.name("telemetry.toolchain.example")],
                sent: size("8.0 KB", 8000), received: size("2.0 KB", 2000),
                verdict: .new, verdictText: "New",
                sentence: [
                    .lead("New:", .new), .words("a tool "), .name("Claude Code"), .words(" ran ("), .name("npx"),
                    .words(") contacted "), .name("Toolchain telemetry"), .words(" for the first time."),
                ],
                project: "acme-api", tool: [.name("npx")], firstSeen: newFirstSeen("9:26")
            ).row,
            Sample(
                id: 11, actor: .agent, secondsAgo: 2878, who: "Claude Code",
                what: [.words("Downloaded 38 MB · 41 connections")],
                destination: [.name("npm")], host: [.name("registry.npmjs.org")],
                sent: size("120 KB", 120_000), received: size("38 MB", 38_000_000),
                verdict: .inScope, verdictText: "In scope",
                sentence: [.name("Claude Code"), .words(" downloaded 38 MB from "), .name("npm"), .words(".")],
                project: "acme-api", firstSeen: seenBefore
            ).row,
            Sample(
                id: 10, actor: .other, secondsAgo: 1920, who: "Safari",
                what: [.words("Received data")],
                destination: [.words("Not kept")], host: nil,
                sent: size("250 KB", 250_000), received: size("11 MB", 11_250_000),
                verdict: .allowed, verdictText: "Allowed",
                sentence: [.name("Safari"), .words(" received 11 MB.")],
                firstSeen: "Not kept"
            ).row,
            Sample(
                id: 9, actor: .bot, secondsAgo: 24676, who: "OpenClaw",
                what: [.words("Talked to "), .name("Gmail")],
                destination: [.name("Gmail")], host: [.name("mail.google.com")],
                sent: notKnown, received: notKnown,
                verdict: .inScope, verdictText: "In scope",
                sentence: [.name("OpenClaw"), .words(" talked to "), .name("Gmail"), .words(".")],
                firstSeen: seenBefore
            ).row,
        ].sorted { ($0.time, $0.id) > ($1.time, $1.id) }

        /// The row B4 draws selected: the first contact through npx at 09:26.
        static let selected = ActivityLine.Identity(12)

        /// The sample rows at 4×, with the gap.
        static let timeline = ActivityTimeline(
            lines: [], rows: rows, now: ActivitySamples.now, depth: .detail, gaps: ActivitySamples.gaps
        )

        /// Every sample row with the events that are not connections and another account's connection among them,
        /// newest first, with the gap.
        static let withEvents = ActivityTimeline(
            lines: [],
            rows: (rows + events + [anotherAccount]).sorted { ($0.time, $0.id) > ($1.time, $1.id) },
            now: ActivitySamples.now,
            depth: .detail,
            gaps: ActivitySamples.gaps
        )
    }

    #Preview("B4, light") {
        WindowPreviewFrame(scheme: .light) {
            ActivityPreviewContent.content(.timeline(ActivityTableSamples.timeline), depth: .detail)
        }
    }

    #Preview("B4, dark") {
        WindowPreviewFrame(scheme: .dark) {
            ActivityPreviewContent.content(.timeline(ActivityTableSamples.timeline), depth: .detail)
        }
    }

    #Preview("B4, a row selected") {
        WindowPreviewFrame(scheme: .light) {
            ActivityPreviewContent.content(
                .timeline(ActivityTableSamples.timeline),
                depth: .detail,
                selection: ActivityTableSamples.selected
            )
        }
    }

#endif
