// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// Names in the 4× table's cells (views.md §12.3 and §13.10; checks 1 to 3 of M2-11's plan): the Actor column is
/// `connectionActor`'s reading, so a subject that does not act is named as the 1× sentence names it; each name is one
/// run at the reading's own place, no character of the words around it is drawn as a name, and VoiceOver gets the
/// plain reading.
@Suite(.hangCeiling)
@MainActor
struct ActivityTableNameTests {
    typealias Base = ActivityFeedTests

    /// A closed connection of the sample day, made by its actor's own program, to make again with another subject.
    static func record() throws -> ConnectionActivity {
        let inputs = try Base.activity().inputs(through: Base.scenario.now)
        for input in inputs {
            if case let .connection(record) = input, record.end != nil, record.tool == .subjectItself {
                return record
            }
        }
        throw Missing.record
    }

    enum Missing: Error {
        case record
        case row
    }

    /// An app named as observed.
    static func app(_ name: String, like record: ConnectionActivity) throws -> Subject {
        try Subject(
            id: record.subject.id, session: nil, kind: .app, name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: record.subject.basis.strength, rule: nil, sessionRootRunning: nil)
        )
    }

    /// The row of one connection made again with a subject and a tool, read through the feed at 4×, and its burst.
    static func row(
        _ subject: Subject,
        tool: ConnectionActivity.Tool? = nil
    ) async throws -> (row: ActivityTableRow, burst: Burst) {
        let record = try ActivityTableFeedTests.remade(record(), subject: subject, tool: tool)
        let now = Base.scenario.now
        let inputs: [BurstGrouper.Input] = [.connection(record), .watermark(DemoActivity.watermark(at: now))]
        let feed = ActivityFeed(source: ActivitySource { _ in inputs }, context: Base.context, now: { now })
        let timeline = await ActivityTableFeedTests.read(feed, depth: .detail)
        guard let row = timeline?.rows.first, let burst = BurstGrouper.group(inputs).first else { throw Missing.row }
        return (row, burst)
    }

    @Test(arguments: ActivityLineMappingTests.hostile)
    func `a hostile actor stays in the Actor column, drawn from its spans`(name: String) async throws {
        let (row, burst) = try await Self.row(Self.app(name, like: Self.record()))
        let actor = Sentence.connectionActor(burst, context: Base.context)
        ActivityTableFeedTests.expectCell(row.who, actor)
        let styled = actor.reading(.styled)
        let inNames = styled.names.reduce(0) { $0 + styled.text[$1.range].unicodeScalars.count }
        let drawnAsNames = row.who.text.runs.filter { $0[ActivityNameRun.self] != nil }.reduce(0) {
            $0 + row.who.text[$1.range].unicodeScalars.count
        }
        #expect(drawnAsNames == inNames, "no character of the words around a name is drawn as one")
        for run in row.who.text.runs where run[ActivityNameRun.self] != nil {
            #expect(run.font == ActivityStyle.nameFont(.body))
        }
        // The name never stands in any other cell.
        for cell in [row.what, row.destination] + (row.destinationDetail.map { [$0] } ?? []) {
            #expect(ActivityTableFeedTests.nameRuns(cell).allSatisfy { !$0.contains(name) || name.count < 3 })
        }
    }

    /// Pinned word for word: the Actor column is the actor as the 1× sentence names it, never the agent alone.
    @Test func `the Actor column names the actor as the 1× sentence does`() async throws {
        let record = try Self.record()
        let you = try await Self.row(Self.app("You", like: record)).row
        #expect(String(you.who.text.characters) == "A program named You")
        #expect(you.who.spoken == "A program named You")
        #expect(ActivityTableFeedTests.nameRuns(you.who) == ["You"])
        let bob = try await Self.row(Self.app("Zed Bob", like: record)).row
        #expect(String(bob.who.text.characters) == "Zed Bob")
        #expect(bob.who.spoken == "\u{201C}Zed Bob\u{201D}")
        let leftOver = try Subject(
            id: record.subject.id, session: SessionID(rawValue: UUID()), kind: .agent,
            name: .observed(ObservedString("Claude Code")),
            basis: Subject.Basis(strength: record.subject.basis.strength, rule: nil, sessionRootRunning: .known(false))
        )
        let curl = try await Self.row(leftOver, tool: .named(ObservedString("curl"))).row
        #expect(String(curl.who.text.characters) == "A program left over from Claude Code's session (curl)")
        #expect(ActivityTableFeedTests.nameRuns(curl.who) == ["Claude Code", "curl"])
    }
}
