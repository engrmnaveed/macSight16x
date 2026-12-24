// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// Claude Code's session on the sample day at 10:02 in the words of its page (B7), row by row, as
/// `docs/engineering/views.md` §14.9 tables them.
struct DemoSessionWordsTests {
    let subject: Subject
    let day: LedgerDay

    init() throws {
        let inputs = try Activity.make().inputs(through: Day.now)
        let agent = try #require(Day.scenario.actors.first { $0.name.untrusted == "Claude Code" })
        subject = try #require(Activity.records(inputs).first { $0.subject.id == agent.id }?.subject)
        let life = LedgerScope.Life(start: .began(Day.at(9, 12)))
        day = DemoLedgerTests.day(of: inputs, scope: LedgerScope(subject, life: life))
    }

    static func cells(_ entry: LedgerEntry) -> String {
        let row = SessionPlaceRow(entry, context: Activity.context)
        let name = [row.title, row.detail].compactMap { $0?.sentence.text }.joined(separator: " / ")
        return [row.group.title, name, row.status.text, row.amount.text].joined(separator: " | ")
    }

    /// What the guide's day can know.
    static let everything = DayKnowledge(names: true, amounts: true, decisions: true)

    static func summary(_ day: LedgerDay, of subject: Subject, commands: Figure<Int>? = nil) throws -> SessionSummary {
        try SessionSummary(
            day, of: subject, commands: commands ?? Figure(notKnown: .notCovered), knowing: everything
        )
    }

    @Test func `the sentence, the caption and the lanes' totals are the frame's`() throws {
        let summary = try Self.summary(day, of: subject, commands: Figure(exactly: 212))
        let context = Activity.context
        #expect(Sentence.sessionSummary(summary, depth: .glance, context: context)?.text
            == "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, received 61 MB, "
            + "and ran 212 commands.")
        #expect(Sentence.sessionCaption(summary, context: context)?.text == "14 services, grouped by what they are")
        #expect(Sentence.sessionNetwork(summary, context: context)?.text == "14 services, 2 new")
        #expect(Sentence.sessionCommands(summary, context: context)?.text == "212 commands")
        #expect(Sentence.timelineSpan(from: Day.at(9, 12), to: nil, now: Day.now, context: context)?.text
            == "09:12 to now")
    }

    /// Each session's page opens from its row in the Agents list, and says of the session what the row did. The bot
    /// has run for 19 days, so its row and its sentence are of today, and say so.
    @Test func `every session's page agrees with its row in the list`() throws {
        let context = Activity.context
        let inputs = try Activity.make().inputs(through: Day.now)
        let sentences = try DemoAgentsTests.rows().map { row in
            let scope = LedgerScope(row.run.subject, life: LedgerScope.Life(start: row.run.start))
            let session = DemoLedgerTests.day(of: inputs, scope: scope)
            let summary = try Self.summary(session, of: row.run.subject)
            let services = try #require(Sentence.sessionNetwork(summary, context: context)).text
            let totals = try #require(row.totals.flatMap { Sentence.serviceTotals($0, context: context) }).text
            let said = summary.period == .today ? "today: \(services)" : services
            #expect(
                totals.lowercased().hasPrefix("\(said.lowercased()) · sent "),
                "the row says \(totals), and the page \(services)"
            )
            return Sentence.sessionSummary(summary, depth: .glance, context: context)?.text
        }
        #expect(sentences == [
            "In this session Claude Code talked to 14 services (2 new), sent 3.4 MB, and received 61 MB.",
            "In this session Cursor talked to 6 services, sent 1.1 MB, and received 18 MB.",
            "In this session Codex talked to 4 services, sent 210 KB, and received 2.3 MB.",
            "Today in this session OpenClaw talked to at least 9 services, sent at least 640 KB, and "
                + "received at least 4.8 MB.",
        ])
    }

    /// The first release's day (`--demo-sampled`). Claude Code reached this Mac's own Postgres too, which is a service
    /// in neither: with no name an address and a port of this Mac are all there is.
    @Test func `on the day the sampler alone sees every session's page agrees with its row in the list`() throws {
        let context = Activity.context
        let agents = try DemoAgentsTests.agents(seenBy: .sampler)
        var postgres = 0
        let words = try DemoAgentsTests.rows(seenBy: .sampler).map { row in
            let id = try #require(row.run.subject.session)
            let reading = try #require(agents.sessionReading(of: id, at: Day.now))
            let session = reading.day(at: Day.now)
            postgres += session.entries.count { DemoLedgerTests.title($0) == "This Mac:5432" }
            let summary = try SessionSummary(
                session, of: row.run.subject, commands: Figure(notKnown: .notCovered),
                knowing: reading.knowledge(of: session)
            )
            let places = try #require(Sentence.sessionNetwork(summary, context: context)).text
            let totals = try #require(row.totals.flatMap { Sentence.serviceTotals($0, context: context) }).text
            let said = summary.period == .today ? "today: \(places)" : places
            #expect(totals.lowercased() == said.lowercased(), "the row says \(totals), and the page \(places)")
            return totals
        }
        #expect(Set(words) == [
            "At least 15 addresses", "At least 6 addresses", "At least 4 addresses", "Today: at least 9 addresses",
        ])
        #expect(postgres == 1)
    }

    /// The sample day read an hour late, of a source that has read nothing since 10:02: each page says "at least" of
    /// what its row does, and the two have one line that says why.
    @Test func `an hour behind, each page and its row say at least, and the same line`() throws {
        let late = Day.now.addingTimeInterval(3600)
        let context = Activity.context
        let inputs = try Activity.make().inputs(through: Day.now)
        let list = ActorsToday(toldOf: inputs, at: late)
        let line = "Sight has read connections only through 10:02, so any made since then may not be counted."
        #expect(Sentence.connectionsBehind(list, context: context)?.text == line)
        let rows = try DemoAgentsTests.rows(late: 3600)
        #expect(rows.count == 4)
        for row in rows {
            let scope = LedgerScope(row.run.subject, life: LedgerScope.Life(start: row.run.start))
            let session = DemoLedgerTests.day(of: inputs, scope: scope, at: late)
            let summary = try Self.summary(session, of: row.run.subject)
            let services = try #require(Sentence.sessionNetwork(summary, context: context)).text
            let totals = try #require(row.totals.flatMap { Sentence.serviceTotals($0, context: context) }).text
            let said = summary.period == .today ? "today: \(services)" : services
            #expect(services.lowercased().hasPrefix("at least "), "\(services)")
            #expect(
                totals.lowercased().hasPrefix("\(said.lowercased()) · sent at least "),
                "the row says \(totals), and the page \(services)"
            )
            #expect(Sentence.connectionsBehind(session, context: context)?.text == line)
        }
        // Asked at 10:02 itself, neither has a line.
        let now = ActorsToday(toldOf: inputs, at: Day.now)
        #expect(Sentence.connectionsBehind(now, context: context) == nil)
        #expect(Sentence.connectionsBehind(day, context: context) == nil)
    }

    /// Departures from B7, each the destinations list's own (`DemoLedgerWordsTests`): Postgres is "This Mac"; Acme
    /// staging reads as the host it is, and so says what was sent to it; the person kept the upload stopped, so it
    /// reads "Stopped by you"; and a size has its formatter's digits ("8.0 KB").
    static let shown = [
        "Model providers | Anthropic | In scope | received 6.2 MB",
        "Code hosting | GitHub | In scope | received 14 MB",
        "Package registries | npm | In scope | received 38 MB",
        "Package registries | PyPI | In scope | received 2.1 MB",
        "Analytics | Toolchain telemetry | New | sent 8.0 KB",
        "This Mac | This Mac / this Mac only | In scope | received 96 KB",
        "Unrecognized | staging.acme-api.example | In scope | sent 180 KB",
        "Unrecognized | files.drop.example | Stopped by you | nothing was sent",
    ]

    @Test func `the eight rows in sight are the frame's, and the rest are folded`() {
        let fold = SessionFold(day, knowing: Self.everything, context: Activity.context)
        #expect(fold.shown.map(Self.cells) == Self.shown)
        #expect(fold.all.count == 14 && fold.folded.count == 6)
        #expect(fold.line?.text == "6 more, all in scope.")
    }
}
