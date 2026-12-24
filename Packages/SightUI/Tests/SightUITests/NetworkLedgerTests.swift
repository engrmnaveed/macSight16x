// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// The destinations ledger as a value (views.md §15): its groups and their rules, the identities, the users' marks and
/// what a row prints.
struct NetworkLedgerTests {
    private func row(_ id: String, _ group: NetworkGroup = NetworkSamples.codeHosting) -> NetworkRow {
        NetworkSamples.Sample(
            id: id, group: group, title: "Service", detail: "Owner",
            users: NetworkSamples.users([.agent], "Claude Code"), data: NetworkSamples.size("1 KB")
        ).row
    }

    // MARK: Groups

    /// A group is a run of rows of one kind: its name stands on the first, and a hairline above it unless it is the
    /// first group.
    @Test func `a group starts where the kind changes`() {
        let rows = [
            row("a", NetworkSamples.modelProviders), row("b", NetworkSamples.codeHosting),
            row("c", NetworkSamples.codeHosting), row("d", NetworkSamples.messaging),
        ]
        let entries = NetworkLedger(rows: rows).entries
        #expect(entries.map(\.place) == [0, 1, 2, 3])
        #expect(entries.map(\.startsGroup) == [true, true, false, true])
        #expect(entries.map(\.hasRuleAbove) == [false, true, false, true], "no rule above the first group")
    }

    /// The order is the ledger's: a kind that comes again after another starts a group again, drawn as given.
    @Test func `a kind that comes again after another starts a group again`() {
        let rows = [
            row("a", NetworkSamples.codeHosting), row("b", NetworkSamples.messaging),
            row("c", NetworkSamples.codeHosting),
        ]
        #expect(NetworkLedger(rows: rows).entries.map(\.startsGroup) == [true, true, true])
        #expect(NetworkLedger(rows: rows).rows.map(\.id.rawValue) == ["a", "b", "c"], "no row is put elsewhere")
    }

    /// Two groups are one when their kinds are the same, whatever words they carry.
    @Test func `a group is its kind`() {
        let rows = [
            row("a", NetworkGroup(kind: .codeHosting, title: "Code hosting")),
            row("b", NetworkGroup(kind: .codeHosting, title: "Code hosts")),
        ]
        #expect(NetworkLedger(rows: rows).entries.map(\.startsGroup) == [true, false])
    }

    @Test func `an empty ledger has no entries`() {
        #expect(NetworkLedger(rows: []).entries.isEmpty)
    }

    /// No identity is drawn twice: a row whose identity an earlier row has is left out, the first kept.
    @Test func `a row whose identity is already in the ledger is left out`() {
        let first = row("a"), second = row("b"), again = NetworkSamples.Sample(
            id: "a", group: NetworkSamples.messaging, title: "Other", detail: "Owner",
            users: NetworkSamples.users([.bot], "OpenClaw"), data: NetworkSamples.size("2 KB")
        ).row
        let ledger = NetworkLedger(rows: [first, second, again])
        #expect(ledger.rows == [first, second])
    }

    /// A ledger says how many rows it left out for an identity it already had, a value a later piece can test and
    /// log, so that nothing is dropped silently (the fix round's F7).
    @Test func `a ledger counts the rows it left out`() {
        let one = row("a"), two = row("b")
        #expect(NetworkLedger(rows: [one, two]).omitted == 0)
        #expect(NetworkLedger(rows: []).omitted == 0)
        #expect(NetworkLedger(rows: [one, two, one, two, one]).omitted == 3)
        let ledger = NetworkLedger(rows: [one, one])
        #expect(ledger.rows.count == 1 && ledger.omitted == 1)
        #expect(ledger != NetworkLedger(rows: [one]), "the count is part of the value")
    }

    @Test func `a ledger and a page are values`() {
        #expect(NetworkSamples.ledger == NetworkLedger(rows: NetworkSamples.rows))
        #expect(NetworkSamples.cardPage == .list(NetworkList(card: .byPlace(NetworkSamples.ledger))))
        #expect(NetworkPage.unavailable(NetworkSamples.unavailable) != NetworkSamples.cardPage)
        #expect(NetworkSamples.day == .list(NetworkSamples.dayList()) && NetworkSamples.day != NetworkSamples
            .dayOffline)
        #expect(NetworkSamples.ledger != NetworkLedger(rows: Array(NetworkSamples.rows.dropLast())))
    }

    // MARK: Used by

    /// Up to three users are three marks; with more, two marks and the rest counted in "+N" (the column holds three).
    @Test func `the users are up to three marks, or two and a count`() {
        let marks: [ActivityLine.Actor] = [.agent, .bot, .system, .other]
        // `given` marks and `more` besides, for `drawn` marks and `rest` counted.
        struct Case {
            let given: Int
            let more: Int
            let drawn: Int
            let rest: Int
        }
        let cases = [
            Case(given: 0, more: 0, drawn: 0, rest: 0), Case(given: 1, more: 0, drawn: 1, rest: 0),
            Case(given: 2, more: 0, drawn: 2, rest: 0), Case(given: 3, more: 0, drawn: 3, rest: 0),
            Case(given: 4, more: 0, drawn: 2, rest: 2), Case(given: 4, more: 6, drawn: 2, rest: 8),
            Case(given: 2, more: 1, drawn: 2, rest: 1), Case(given: 3, more: 2, drawn: 2, rest: 3),
            Case(given: 1, more: 5, drawn: 1, rest: 5),
        ]
        for item in cases {
            let users = NetworkRow.Users(actors: Array(marks.prefix(item.given)), more: item.more, spoken: "")
            #expect(users.total == item.given + item.more)
            #expect(users.shown.marks == Array(marks.prefix(item.drawn)), "\(item)")
            #expect(users.shown.rest == item.rest, "\(item)")
        }
        #expect(NetworkRow.Users(actors: [.agent], more: -3, spoken: "").more == 0, "a negative count is none")
    }

    /// Past the most users a place lists, only that there are others is known: the count is drawn "63+", never "+63",
    /// which would say that every one was counted. With no more than the marks there is no count to be at least.
    @Test func `users that were not all counted are drawn as at least that many`() {
        let formatter = GlanceSamples.formatter
        // The most a place lists, 64, and one more at least: two marks, then at least 63.
        let full = NetworkRow.Users(
            actors: Array(repeating: .other, count: 64), more: 1, isAtLeast: true, spoken: ""
        )
        #expect(full.shown.marks.count == 2 && full.shown.rest == 63)
        #expect(NetworkUsersCell.count(full.shown.rest, isAtLeast: full.isAtLeast, formatter) == "63+")
        // One listed and others: its mark, and at least one more.
        let one = NetworkRow.Users(actors: [.agent], more: 1, isAtLeast: true, spoken: "")
        #expect(one.shown.marks == [.agent] && one.shown.rest == 1)
        #expect(NetworkUsersCell.count(one.shown.rest, isAtLeast: one.isAtLeast, formatter) == "1+")
        let exact = NetworkRow.Users(actors: [.agent, .bot, .system], more: 9, spoken: "")
        #expect(NetworkUsersCell.count(exact.shown.rest, isAtLeast: exact.isAtLeast, formatter) == "+10")
        #expect(!NetworkRow.Users(actors: [.agent], more: 0, isAtLeast: true, spoken: "").isAtLeast)
        #expect(!NetworkRow.Users(actors: [.agent], more: -1, isAtLeast: true, spoken: "").isAtLeast)
    }

    // MARK: Printing

    /// Printing a row, an identity or a group's rows shows none of their words (CLAUDE.md, hard rule 4).
    @Test func `printing a row shows none of its words`() {
        let hostile = "files.drop.example-HOSTILE-7f3a"
        let row = NetworkRow(
            id: NetworkRow.Identity("id-\(hostile)"), group: NetworkSamples.unrecognized, form: .place,
            title: NetworkSamples.cell(hostile, style: .data), titleContent: .host,
            detail: NetworkSamples.cell("detail-\(hostile)"),
            users: NetworkSamples.users([.agent], "users-\(hostile)"), data: NetworkSamples.size("data-\(hostile)"),
            firstSeen: "seen-\(hostile)", status: .stopped, statusText: "status-\(hostile)"
        )
        var dumped = ""
        dump(row, to: &dumped)
        dump(row.id, to: &dumped)
        for text in [
            "\(row)", String(reflecting: row), "\(row.id)", String(reflecting: row.id), dumped,
            "\(NetworkLedger(rows: [row]).entries.map(\.row))",
        ] {
            #expect(!text.contains("HOSTILE"), "\(text)")
        }
        #expect(row.id.rawValue == "id-\(hostile)", "the identity is held as given")
    }

    // MARK: Groups' symbols

    @Test func `every group has a symbol of its own`() {
        let symbols = NetworkGroup.Kind.allCases.map(\.symbol)
        #expect(symbols.count == 14 && Set(symbols).count == symbols.count)
        #expect(symbols.allSatisfy { !$0.isEmpty })
    }

    /// A name that is no symbol draws nothing, and says nothing of it: it has no size.
    @Test @MainActor func `every group's symbol is one the system has`() throws {
        let size = { (name: String) in
            try #require(WindowCheck.rects(of: Image(systemName: name).frameProbe("symbol"))["symbol"]).size
        }
        for kind in NetworkGroup.Kind.allCases {
            #expect(try size(kind.symbol).width > 4, "\(kind)")
        }
        #expect(try size("no.symbol.of.this.name").width <= 4, "or the sizes above say nothing")
    }

    // MARK: A service's line

    /// The owner follows the name on one line, in its own run, marked, with the font and color of an owner: the run is
    /// found by its mark, never by searching the text, and nothing in a hostile owner or name is read as Markdown, a
    /// link or a style.
    @Test func `the owner's run is its own, by its mark`() throws {
        let hostile = "**x** [a](b) `c` %@ <b>d</b>"
        for (name, owner) in [("Anthropic", "Anthropic, PBC"), (hostile, "Owner"), ("Name", hostile)] {
            let line = NetworkServiceCell.line(
                title: NetworkSamples.cell(name), owner: NetworkSamples.cell(owner)
            )
            #expect(String(line.characters) == "\(name) \(owner)", "drawn as given")
            let marked = line.runs.filter { $0[NetworkOwnerRun.self] == true }
            #expect(marked.count == 1)
            let run = try #require(marked.first)
            #expect(String(line[run.range].characters) == owner, "the owner's run is the owner")
            #expect(run.font == TypeStyle.caption.font && run.foregroundColor == SightColor.ink3)
            #expect(line.runs.allSatisfy { $0.link == nil && $0.inlinePresentationIntent == nil })
            let unmarked = line.runs.filter { $0[NetworkOwnerRun.self] == nil }
            #expect(unmarked.map { String(line[$0.range].characters) }.joined() == "\(name) ")
        }
        let alone = NetworkServiceCell.line(title: NetworkSamples.cell("npm"), owner: nil)
        #expect(String(alone.characters) == "npm" && alone.runs.allSatisfy { $0[NetworkOwnerRun.self] == nil })
    }

    /// What a place's lines are drawn as: the text as given, one run each, no link and no emphasis.
    @Test func `a host is drawn as it is`() {
        let hostile = "**x** [a](b) `c` %@"
        let cell = NetworkSamples.cell(hostile, style: .data)
        #expect(String(cell.text.characters) == hostile)
        #expect(cell.text.runs.count == 1 && cell.text.runs.allSatisfy { $0.link == nil })
    }
}
