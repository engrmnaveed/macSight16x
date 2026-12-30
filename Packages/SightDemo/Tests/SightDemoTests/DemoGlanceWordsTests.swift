// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The sample day at 10:02 in the words of Glance's agents (A3) and of the Now view's (B1), as
/// `docs/engineering/views.md` §16.1 has them.
struct DemoGlanceWordsTests {
    let inputs: [BurstGrouper.Input]
    let day: ListedDay

    init() throws {
        inputs = try Activity.make().inputs(through: Day.now)
        day = try DemoAgentsTests.day()
    }

    func runs(in place: StatusSentence.Place, isOffline: Bool = false) -> ActiveRuns {
        ActiveRuns(day, isOffline: isOffline, in: place, context: Activity.context)
    }

    /// The top places of the session of a row, from its own ledger. Of an agent with several it is the first in the
    /// list: Claude Code's in acme-api.
    func places(_ name: String) throws -> TopPlaces {
        try places(#require(day.runs.first { DemoAgentsTests.name($0.run.subject) == name }))
    }

    func places(_ row: ListedRun) -> TopPlaces {
        let scope = LedgerScope(row.run.subject, life: LedgerScope.Life(start: row.run.start))
        return TopPlaces(
            DemoLedgerTests.day(of: inputs, scope: scope),
            knowing: DemoSessionWordsTests.everything,
            treatedAsBrowser: nil,
            context: Activity.context
        )
    }

    static func cells(_ row: ActiveRunRow) -> String {
        [
            row.name.text, row.project?.reading(.styled).text, row.length?.text, row.line?.text, row.places?.text,
        ]
        .compactMap(\.self).joined(separator: " | ")
    }

    static func cells(_ row: TopPlaceRow) -> String {
        [row.title.sentence.text, row.detail?.sentence.text, row.received, row.sent].map { $0 ?? "-" }
            .joined(separator: " | ")
    }

    // MARK: Glance

    /// A3's four rows in its order. Its second is Cursor, "Talking to GitHub": the day has Claude Code's session in
    /// storefront-web there (M2-41), and no row for Cursor, an app. The two rows of one agent are told apart by where
    /// each works, also in the words of the button that opens one. A3 words the bot's state and the idle agent's its
    /// own way ("Always on for 19 days · last active 03:10", "Idle for 22 min"), where the rows here have the Agents
    /// list's words.
    @Test func `the rows of Glance are the frame's four, with Claude Code twice and Cursor in none`() {
        let runs = runs(in: .glance)
        #expect(runs.rows.map(Self.cells) == [
            "Claude Code | acme-api | Talking to Anthropic",
            "Claude Code | storefront-web | Talking to Anthropic",
            "OpenClaw | Always on · 19 days",
            "Codex | infra-scripts | Idle 22 min",
        ])
        #expect(runs.more == nil)
        #expect(runs.rows.map { $0.opens?.show.text } == [
            "Show what Claude Code is talking to in acme-api", "Show what Claude Code is talking to in storefront-web",
            "Show what OpenClaw is talking to", "Show what Codex is talking to",
        ])
    }

    @Test func `offline, only the idle agent does not wait`() {
        #expect(runs(in: .glance, isOffline: true).rows.map { $0.line?.text } == [
            "Waiting for a connection", "Waiting for a connection", "Waiting for a connection", "Idle 22 min",
        ])
    }

    /// Read ten minutes late, of a source that has read nothing since 10:02: whom an agent was talking to then, and
    /// whether it worked or was idle, may have changed since. How long each has run goes by the processes, which were
    /// read to 10:02 too. The Now view lists Codex then, since it is not known to be idle.
    @Test func `behind, nobody is talking to anyone, and nobody is said to be working or idle`() throws {
        let behind = try DemoAgentsTests.day(late: 600)
        let glance = ActiveRuns(behind, isOffline: false, in: .glance, context: Activity.context)
        #expect(Set(glance.rows.map(Self.cells)) == [
            "Claude Code | acme-api | Running for 50 min", "Claude Code | storefront-web | Running for 1 h 15 min",
            "Codex | infra-scripts | Running for 1 h 57 min", "OpenClaw | Always on · 19 days",
        ])
        #expect(glance.rows.count == 4)
        let window = ActiveRuns(behind, isOffline: false, in: .window, context: Activity.context)
        #expect(window.rows.map { $0.line?.text } == ["Running.", "Running.", "Running.", nil])
    }

    /// A3's open row: npm, GitHub and Anthropic, and "11 more services in Agents". The frame has "github.com" alone
    /// under GitHub, which the day reached by the three hosts of the guide's own table (§8).
    @Test func `the top places of Claude Code are the frame's`() throws {
        let top = try places("Claude Code")
        #expect(top.rows.map(Self.cells) == [
            "npm | registry.npmjs.org | 38 MB | 120 KB",
            "GitHub | github.com and 2 more | 14 MB | 2.1 MB",
            "Anthropic | api.anthropic.com | 6.2 MB | 940 KB",
        ])
        #expect(top.more?.text == "11 more services in Agents")
        #expect(top.period == nil)
        #expect(top.rows.first?.spoken == "received 38 MB and sent 120 KB")
    }

    /// OpenClaw has run for 19 days, and its early connections were seen by looks, which count no bytes. Seven hosts
    /// tie for its third place, and the first of them by its bytes has it.
    @Test func `the bot's top places are of today, and at least`() throws {
        let top = try places("OpenClaw")
        #expect(top.period?.text == "Today")
        #expect(top.rows.map(\.title.sentence.text) == ["Gmail", "Telegram", "api.weather-feed.example"])
        #expect(top.rows.last?.detail?.sentence.text == "Not recognized")
        #expect(top.rows.prefix(2).map(\.received) == ["at least 3.0 MB", "at least 1.1 MB"])
        #expect(top.rows.prefix(2).map(\.sent) == ["at least 200 KB", "at least 300 KB"])
        #expect(top.more?.text == "At least 6 more services in Agents")
    }

    /// Every session's line for the rest and its rows add up to what its row in the Agents list counts.
    @Test func `what shows and what does not add up to the list's count`() {
        #expect(day.runs.map { places($0).more?.text } == [
            "11 more services in Agents", "2 more services in Agents", "1 more service in Agents",
            "At least 6 more services in Agents",
        ])
        #expect(day.runs.map { $0.totals?.services.value } == [.known(14), .known(5), .known(4), .known(9)])
    }

    /// Ruling R4 on M2-14: no app and nothing of macOS has a connection open at 10:02, so there is no line, where A3
    /// draws "5 apps and macOS are also online."
    @Test func `nothing else is online at 10 02, so no line says so`() {
        #expect(AlsoOnline(day.today, followsRows: true, isOffline: false, context: Activity.context) == nil)
    }

    // MARK: The Now view

    /// B1's three rows, with Claude Code's session in storefront-web where it has Cursor (M2-41). It has "Last checked
    /// Gmail at 03:10." for OpenClaw, which Sight cannot know.
    @Test func `the Now view's rows are the frame's three, with Claude Code twice and Cursor in none`() {
        let runs = runs(in: .window)
        #expect(runs.rows.map(Self.cells) == [
            "Claude Code | acme-api | 50 min | Talking to Anthropic. | 14 services, 2 new",
            "Claude Code | storefront-web | 1 h 15 min | Talking to Anthropic. | 5 services",
            "OpenClaw | Always on · 19 days | Talking to Telegram. | Today: at least 9 services",
        ])
        #expect(runs.more == nil)
        #expect(runs.rows.allSatisfy { $0.opens == nil })
    }
}
