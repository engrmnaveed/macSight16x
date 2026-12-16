// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The session a strip's Who names (views.md §13.11; the lead's rulings F3 and F9 on this piece's review).
extension ActivityTableDetailTests {
    /// Of several starts for one session, the strip reads the one in force at the burst: the latest that began at or
    /// before the burst's first sighting, never one that began after it.
    @Test func `of several starts for one session, the one in force at the burst`() async throws {
        let record = try ActivityTableNameTests.record()
        let session = SessionID(rawValue: UUID())
        let agent = try Subject(
            id: record.subject.id, session: session, kind: .agent, name: .observed(ObservedString("Claude Code")),
            basis: Subject.Basis(strength: record.subject.basis.strength, rule: nil, sessionRootRunning: .known(true))
        )
        func start(_ project: String, _ offset: TimeInterval) throws -> SessionStart {
            try SessionStart(
                subject: agent, project: .known(ObservedString(project)), start: record.firstSeen + offset
            )
        }
        let first = try start("first", -120)
        let second = try start("second", -60)
        let after = try start("after", 60)
        for starts in [[first, second, after], [after, second, first], [second, after, first]] {
            let (row, burst) = try await Self.row(agent, starts: starts)
            #expect(String(row.detail.who.text.characters) == "Claude Code · second", "the latest before the burst")
            #expect(ActivityWording.session(of: burst, in: ActivityWording.sessions(starts)) == second)
        }
        let (late, burst) = try await Self.row(agent, starts: [after])
        #expect(String(late.detail.who.text.characters) == "Claude Code", "a start after the burst is never read")
        #expect(ActivityWording.session(of: burst, in: ActivityWording.sessions([after])) == nil)
        let atBurst = try start("exact", 0)
        let (exact, _) = try await Self.row(agent, starts: [first, atBurst])
        #expect(String(exact.detail.who.text.characters) == "Claude Code · exact", "one that began at the burst")
    }

    /// The 09:26 strip's Who as the app reads the sample day, with the bundled registry: the agent named by its entry,
    /// so neither reading quotes it; read with no registry, as the other tests read the day, the name is observed and
    /// the plain reading quotes it (views.md §13.11 gives both).
    @Test func `the strip's Who reads as the app draws and says it, and with no registry quoted`() async throws {
        let demo = ActivityDemoTests.self
        let activity = try demo.activity()
        let now = demo.scenario.now
        let feed = ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { activity.sessionStarts(through: $0) }
            ),
            context: demo.context,
            now: { now }
        )
        let table = try #require(await ActivityTableFeedTests.read(feed, depth: .detail))
        let row = try #require(table.rows.first { $0.verdict == .new })
        #expect(String(row.detail.who.text.characters) == "Claude Code · acme-api")
        #expect(row.detail.who.spoken == "Claude Code · acme-api")
        let observed = try #require(await ActivityTableFeedTests.read(Self.feed(), depth: .detail))
        let plain = try #require(observed.rows.first { $0.verdict == .new })
        #expect(String(plain.detail.who.text.characters) == "Claude Code · acme-api")
        #expect(plain.detail.who.spoken == "\u{201C}Claude Code\u{201D} · acme-api")
    }
}
