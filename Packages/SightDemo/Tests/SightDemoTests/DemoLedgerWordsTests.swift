// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The sample day at 10:02 in the destinations list's words (B9), row by row, as `docs/engineering/views.md` §15.2
/// tables them. Where a row departs from the frame, the test's comment says which ruling it follows.
struct DemoLedgerWordsTests {
    let day: LedgerDay
    let fold: LedgerFold

    init() throws {
        day = try DemoLedgerTests.day(of: Activity.make().inputs(through: Day.now))
        fold = LedgerFold(day, context: Activity.context)
    }

    /// A row's cells in B9's order, joined as the table below writes them.
    static func cells(_ entry: LedgerEntry) -> String {
        let row = DestinationRow(entry, context: Activity.context)
        let service = [row.title, row.detail].compactMap { $0?.sentence.text }.joined(separator: " / ")
        return [
            row.group.title, service, row.users.text.text, row.data.text, row.firstSeen.text, row.status.text,
        ].joined(separator: " | ")
    }

    /// What is under a host or an address Sight does not recognize (B9).
    static let host = "An address Sight doesn't recognize. Owner not known."

    /// The rows that show before "Show all": twelve of the person's own, and the one of another account's beside them.
    ///
    /// Departures from B9: the numbers are the sample day's own (ruling Q2 on M2-13), each at least, since Sight was
    /// not running from 3:25 to 7:41 AM, so the stopped upload reads "Not known" and not "Nothing sent"; Postgres is
    /// "This Mac" (Q5); Acme staging reads as the host it is (Q5); Gmail and Anthropic read "Allowed", since an app
    /// with no scope and a possible agent used them too (Q18); a first contact has no date but today's (Q16); Slack is
    /// not in the demo's knowledge base; the owners are those the knowledge base names.
    static let shown = [
        "Model providers | Anthropic / Anthropic | aider, Cursor, and Claude Code | At least 13 MB | Seen before "
            + "| Allowed",
        "Code hosting | GitHub / GitHub | Codex, Cursor, and Claude Code | At least 28 MB | Seen before | In scope",
        "Package registries | npm / GitHub | Cursor and Claude Code | At least 41 MB | Seen before | In scope",
        "Package registries | PyPI / Python Software Foundation | Claude Code | At least 2.1 MB | Seen before "
            + "| In scope",
        "Messaging | Gmail / Google | OpenClaw and Mail | At least 14 MB | Seen before | Allowed",
        "Messaging | Telegram / Telegram | OpenClaw | At least 1.4 MB | Seen before | In scope",
        "Analytics | Toolchain telemetry / Example Toolchain | Claude Code | At least 10 KB | New today, 09:26 | New",
        "This Mac | This Mac / this Mac only | Claude Code | At least 108 KB | Seen before | In scope",
        "Browsers | Not kept / Sight doesn't keep what browsers are connected to. | Safari | At least 92 MB "
            + "| Not kept | Allowed",
        "Unrecognized | Another account on this Mac / 192.0.2.17 | Not known | At least 12 KB sent | Not known "
            + "| Seen only",
        "Unrecognized | files.drop.example / \(host) | Claude Code | Not known | New today, 09:40 | Stopped by you",
        "Unrecognized | staging.acme-api.example / \(host) | Claude Code | At least 180 KB sent | Seen before "
            + "| In scope",
        "Unrecognized | cache.audio-stream.example / \(host) | Spotify | At least 100 KB sent | Seen before | Allowed",
    ]

    @Test func `the rows shown first read as the table in views.md`() {
        #expect(fold.shown.map(Self.cells) == Self.shown)
    }

    /// The rest are the sample day's hosts, newest first, each let through because the program has no scope.
    @Test func `the rows behind Show all are the calm hosts`() {
        let hidden = fold.all.filter { !fold.shown.contains($0) }
        #expect(hidden.count == 15 && fold.all.count == 28)
        #expect(hidden.allSatisfy { Self.cells($0).hasPrefix("Unrecognized | ") })
        #expect(hidden.allSatisfy { Self.cells($0).hasSuffix(" sent | Seen before | Allowed") })
        #expect(hidden.map(\.firstSeen) == hidden.map(\.firstSeen).sorted(by: >))
        #expect(fold.footer?.text == "15 more services, all in scope or allowed.")
        #expect(fold.showAll?.text == "Show all 28")
    }

    /// B9's own words but for the numbers, and "Sight saw" in place of "Today": the day has a gap, a part of it was
    /// only looked at every five seconds, and a browser and another account went online (ruling Q7; `docs/decisions.md`
    /// #98 and #62 a).
    @Test func `the day's sentences say what Sight saw and what it may have missed`() throws {
        let summary = try #require(
            LedgerSummary(day, source: nil, beganAtErase: false, context: Activity.context)
        )
        #expect(summary.headline?.text == "Sight saw this Mac talk to 26 services today.")
        #expect(summary.stopped?.text == "At least 1 address Sight doesn't recognize was stopped.")
        #expect(summary.notes.map(\.text) == [
            "Sight looked every 5 seconds from 03:00 to 03:25, so short connections may have been missed.",
            "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted.",
            "Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't "
                + "counted.",
            "Another account's places aren't counted.",
        ])
        #expect(summary.closing == nil)
        #expect(day.placesNotListed(context: Activity.context).isEmpty)
    }

    /// B9's three lines beneath GitHub, with the sample day's addresses and counts.
    @Test func `an open row lists its hosts, each with its address, port and connections`() throws {
        let entry = try #require(day.entries.first { DemoLedgerTests.title($0) == "github" })
        let lines = DestinationRow.lines(entry, context: Activity.context).map { line in
            [line.host?.sentence.text, line.address?.sentence.text, line.port, line.connections]
                .map { $0 ?? "-" }.joined(separator: " | ")
        }
        #expect(lines == [
            "github.com | 198.51.100.21 | Port 443 | At least 28 connections",
            "api.github.com | 198.51.100.22 | Port 443 | At least 7 connections",
            "objects.githubusercontent.com | 198.51.100.23 | Port 443 | At least 3 connections",
        ])
    }

    /// The session began after the time Sight was not running, so its page reads whole, as B9 draws a row: "Nothing
    /// sent", and amounts and counts with no "at least". It has no sentence of the day.
    @Test func `the coding agent's session reads whole`() throws {
        let inputs = try Activity.make().inputs(through: Day.now)
        let agent = try #require(Day.scenario.actors.first { $0.name.untrusted == "Claude Code" })
        let subject = try #require(Activity.records(inputs).first { $0.subject.id == agent.id }?.subject)
        let life = LedgerScope.Life(start: .began(Day.at(9, 12)))
        let session = DemoLedgerTests.day(of: inputs, scope: LedgerScope(subject, life: life))
        let cells = LedgerFold(session, context: Activity.context).all.map(Self.cells)
        #expect(cells.count == 14)
        #expect(cells.filter { $0.contains("At least") || $0.contains("Not known") }.isEmpty)
        #expect(cells.contains("Unrecognized | files.drop.example / \(Self.host) | Claude Code | Nothing sent "
                + "| New today, 09:40 | Stopped by you"))
        #expect(LedgerSummary(session, source: .exact, beganAtErase: false, context: Activity.context) == nil)
    }
}
