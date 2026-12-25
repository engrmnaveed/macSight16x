// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// The end that a start of Sight gives a session which the last run left without one, where the row says no more than
/// a connection made in the session does (store.md §15.9). Nobody told how long such a session went on.
struct SessionBookBareRowTests {
    /// A row that the feed told of, and what may be missing of one.
    enum Missing: CaseIterable {
        case nothing, all, allButOuter, allButProject, allButHost, allButStart
    }

    private static let bare = MadeSession.root(20)

    /// A row first seen at 0 s, as the store has it.
    private static func row(_ missing: Missing, root: SessionRoot = bare) throws -> FlowSession {
        try FlowSession(
            rootProgram: FlowRootProgram(MadeSession.agentProgram, of: root),
            actor: FlowActor(of: .session(root), sessionKind: nil),
            outer: [.nothing, .allButOuter].contains(missing) ? Fixture.root : nil,
            isChainComplete: missing == .nothing,
            project: [.nothing, .allButProject].contains(missing) ? .absent : .unknown(.notReported),
            hostName: [.nothing, .allButHost].contains(missing) ? .absent : .unknown(.notReported),
            firstSeen: Fixture.time(0),
            firstSeenIsStart: [.nothing, .allButStart].contains(missing),
            end: nil
        )
    }

    /// Sight has some rows, looks until 100 s, crashes, and starts again at 140 s.
    private static func restarted(with rows: [FlowSession], telling sessions: [MadeSession] = []) -> CoreBench {
        var bench = CoreBench()
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        bench.commit()
        _ = bench.sink.take(.write(FlowBatch(sessions: rows)))
        bench.pass(100)
        bench.look()
        bench.commit()
        bench.crash(for: 40)
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions(sessions.map(\.session))
        bench.commit()
        return bench
    }

    /// Between the two moments it ended, as far as anybody knows. A row the feed told of was seen until Sight stopped.
    @Test(arguments: Missing.allCases)
    func `the next start says of a bare row only that it was over by then`(missing: Missing) throws {
        let bench = try Self.restarted(with: [Self.row(missing)])
        let end = try #require(bench.sink.sessions[Self.bare]?.end)
        #expect(end.lastSeen == Fixture.time(missing == .all ? 0 : 100))
        #expect(end.foundGone == Fixture.time(140) && !end.isExact)
    }

    /// Those of both kinds are ended at the same start, each by what is known of it.
    @Test func `a bare row takes nothing from the end of another`() throws {
        let (told, bare) = (MadeSession.root(30), MadeSession.root(31))
        let bench = try Self.restarted(with: [Self.row(.nothing, root: told), Self.row(.all, root: bare)])
        #expect(bench.sink.sessions[told]?.end?.lastSeen == Fixture.time(100))
        #expect(bench.sink.sessions[bare]?.end?.lastSeen == Fixture.time(0))
        #expect(bench.sink.sessions.values.allSatisfy { $0.end?.foundGone == Fixture.time(140) })
    }

    /// While it runs the start gives it no end, whoever's it is.
    @Test func `a bare row whose session still runs is given no end`() throws {
        let own = MadeSession(root: Self.bare)
        let bench = try Self.restarted(with: [Self.row(.all)], telling: [own])
        #expect(bench.sink.sessions[Self.bare]?.end == nil && bench.sink.sessions.count == 1)

        let theirs = MadeSession(root: Self.bare, owner: .known(MadeSession.another))
        let other = try Self.restarted(with: [Self.row(.all)], telling: [theirs])
        #expect(other.sink.batches.flatMap(\.sessions).allSatisfy { $0.end == nil })
        #expect(other.sink.batches.flatMap(\.sessionsNotKept) == [Self.bare])
    }
}
