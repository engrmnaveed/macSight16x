// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What the pipeline decides, written by the real store: the store refuses none of it, and what is read back and what
/// the files hold is what it should be (store.md §15.9).
struct PipelineOverStoreTests {
    private static let host = PipelineFlow.browsersHost

    private static let app = PipelineProgram.app(10)
    private static let browser = PipelineProgram.browser(11)
    private static let tool = PipelineProgram.tool(12)

    private static func store() async throws -> (flows: FlowsDatabase, store: FlowStore) {
        let flows = try await FlowsDatabase.make(withGraph: false)
        return (flows, FlowStore(database: flows.database, clock: HandClock()))
    }

    // MARK: - Who and where

    @Test func `an app, a browser and an agent's browser are each stored as they should be`() async throws {
        let (flows, store) = try await Self.store()
        var inSession = PipelineProgram.browser(13)
        inSession.session = Made.root()
        let flowsMade = [
            PipelineFlow(1, Self.app),
            PipelineFlow(2, Self.browser),
            PipelineFlow(3, Self.tool),
            PipelineFlow(4, inSession),
            PipelineFlow(5, Self.app, host: "www.example.com"),
            PipelineFlow(6, Self.browser, host: Self.host),
        ]
        var bench = StoreBench(
            store, [Self.app, Self.browser, Self.tool, inSession],
            sources: [.sampling, .contentFilter(watchOnly: true)]
        )
        await bench.subscribe()
        for flow in flowsMade {
            bench.send(.appeared(flow.record()), of: flow)
        }
        await bench.endLook()
        await bench.pass(20)

        let records = try await bench.records()
        #expect(records.count == 6)
        for flow in flowsMade {
            let record = try #require(records[flow.id])
            let program = try #require(bench.programs[flow.process])
            #expect(record.attribution.actor.key == ActorKey(of: program.actor))
            #expect(record.facts.isFarEndNotKept == program.isBrowser)
            #expect((record.sessionID != nil) == (program.session != nil))
            if !program.isBrowser {
                #expect(record.facts.remote == .known(flow.remote))
            }
            #expect(record.facts.firstSeen == Made.time(0))
        }
        #expect(try flows.copiesOfBrowsersHost() == 0)
        #expect(bench.core.counts.changesRefused == 0)
        #expect(bench.core.counts.writesFailed == 0)
    }

    /// Its program is ruled out as a browser's, and its signature then shows whose it is: what was stored is taken
    /// back, whether the connection is open or over, and the files are rebuilt when Sight quits.
    @Test(arguments: [false, true])
    func `an answer that turns out the browser's takes back where it went`(isOver: Bool) async throws {
        let (flows, store) = try await Self.store()
        var child = PipelineProgram(pid: 20, path: "/opt/example/bin/child", bundle: PipelineProgram.browserBundle)
        child.takenFor = .program(path: ObservedString("/opt/example/bin/child"))
        child.signedAt = 40
        var bench = StoreBench(store, [child], sources: [.contentFilter(watchOnly: true)])
        await bench.subscribe()
        let flow = PipelineFlow(1, child, host: Self.host)
        bench.send(.appeared(flow.record()), of: flow)
        await bench.pass(20)
        #expect(try await bench.record(flow).facts.isFarEndNotKept == false)
        #expect(bench.core.counts.farEndsKept.byPath == 1)
        #expect(try flows.copiesOfBrowsersHost() > 0, "or the test shows nothing")
        if isOver {
            bench.send(.ended(flow.record(end: 20)), of: flow)
        }

        await bench.pass(60)
        let record = try await bench.record(flow)
        #expect(record.facts.isFarEndNotKept)
        #expect((record.facts.end != nil) == isOver)
        #expect(record.attribution.actor.key == ActorKey(of: child.actor))
        #expect(bench.core.counts.farEndsTakenBack.afterStored == 1)
        #expect(await store.compaction == .owed)
        #expect(await bench.quit() == .done)
        #expect(try flows.copiesOfBrowsersHost() == 0)
        #expect(bench.core.counts.changesRefused == 0)
    }

    @Test func `an app that joins the list is cleared from the store and its files`() async throws {
        let (flows, store) = try await Self.store()
        var bench = StoreBench(
            store, [Self.app, Self.browser], sources: [.contentFilter(watchOnly: true)],
            browsers: BrowserList(bundlePaths: [], signatures: [])
        )
        await bench.subscribe()
        let kept = PipelineFlow(1, Self.app, host: "www.example.com")
        let cleared = PipelineFlow(2, Self.browser, host: Self.host)
        for flow in [kept, cleared] {
            bench.send(.appeared(flow.record()), of: flow)
        }
        await bench.pass(20)
        #expect(try flows.copiesOfBrowsersHost() > 0, "or the test shows nothing")
        bench.core.use(PipelineProgram.browsers)
        await bench.takeSteps()
        #expect(try flows.copiesOfBrowsersHost() == 0)
        for flow in [kept, cleared] {
            bench.send(.ended(flow.record(end: 20)), of: flow)
        }
        await bench.pass(20)
        let records = try await bench.records()
        #expect(records[kept.id]?.facts.isFarEndNotKept == false)
        #expect(records[cleared.id]?.facts.isFarEndNotKept == true)
        #expect(records.values.allSatisfy { $0.facts.end?.time != nil })
        #expect(bench.core.counts.changesRefused == 0)
    }

    // MARK: - A start after a stop

    /// Also where a later version of Sight left it, whose run has a source of names that this one does not know.
    @Test(arguments: [false, true])
    func `what a crash left open is ended by the next start, inside its gap`(isLaterVersions: Bool) async throws {
        let (flows, store) = try await Self.store()
        var bench = StoreBench(store, [Self.app, Self.tool])
        await bench.subscribe()
        let before = [PipelineFlow(1, Self.app), PipelineFlow(2, Self.tool)]
        await bench.appear(before[0], before[1])
        await bench.pass(20)
        await bench.endLook()
        await bench.commit()
        #expect(try await store.leftOpen().connections.count == 2)
        #expect(try await store.leftOpen().sessions.count == 1)
        if isLaterVersions {
            try await flows.pool.writeWithoutTransaction { connection in
                try connection.execute(sql: """
                PRAGMA ignore_check_constraints = ON;
                UPDATE flow_run SET name_sources = 8;
                PRAGMA ignore_check_constraints = OFF;
                """)
            }
        }

        let next = FlowStore(database: flows.database, clock: HandClock())
        var again = StoreBench(next, [Self.app, Self.tool], at: 60)
        let after = PipelineFlow(3, Self.app, at: 60)
        await again.subscribe([after])
        await again.pass(20)
        let records = try await again.records()
        #expect(records.count == 3)
        for flow in before {
            let end = try #require(records[flow.id]?.facts.end)
            #expect(end.isInsideGap)
            #expect(end.time == Made.time(60))
            #expect(records[flow.id]?.facts.isFarEndNotKept == false)
        }
        #expect(records[after.id]?.facts.end == nil)
        let left = try await next.leftOpen()
        #expect(left.runs.count == 1)
        #expect(left.connections.map(\.id) == [after.id])
        #expect(left.sessions.isEmpty)
        let seen = try await next.observation(over: Made.time(0) ..< Made.time(120))
        #expect(Set(seen.gaps.map(\.stream)) == [.connections, .processes])
        #expect(seen.gaps.map(\.reason) == [.known(.notRunning), .known(.notRunning)])
        #expect(again.core.counts.changesRefused == 0)
    }

    @Test func `quitting stores what was still held`() async throws {
        let (flows, store) = try await Self.store()
        defer { flows.database.close() }
        var unknown = PipelineProgram.app(30, "Other")
        unknown.knownAt = nil
        var bench = StoreBench(store, [Self.app, unknown])
        await bench.subscribe()
        let flowsMade = [PipelineFlow(1, Self.app), PipelineFlow(2, unknown)]
        await bench.appear(flowsMade[0], flowsMade[1])
        await bench.pass(2)
        #expect(await bench.quit() == .notOwed)
        let records = try await bench.records()
        #expect(records[flowsMade[0].id]?.facts.isFarEndNotKept == false)
        #expect(records[flowsMade[1].id]?.facts.isFarEndNotKept == true)
        #expect(bench.core.counts.farEndsNotKept.quitting == 1)
        #expect(bench.core.counts.changesRefused == 0)
    }

    // MARK: - An erase

    @Test func `after an erase only what is new is stored, and the store takes it`() async throws {
        let (flows, store) = try await Self.store()
        var bench = StoreBench(store, [Self.app, Self.tool])
        await bench.subscribe()
        let old = PipelineFlow(1, Self.app)
        await bench.appear(old)
        await bench.pass(20)
        try await store.eraseActivity(at: bench.moment.store)
        #expect(try await flows.pool.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM flow_run") } == 0)
        bench.core.erase(at: bench.moment)
        let new = PipelineFlow(2, Self.tool, at: 20)
        await bench.subscribe([old, new])
        await bench.pass(20)
        let records = try await bench.records()
        #expect(Set(records.keys) == [new.id])
        #expect(bench.core.counts.changesRefused == 0)
    }

    // MARK: - Many of everything

    /// Made-up afternoons: programs that become known late, late signatures, browsers, sessions, a list that changes,
    /// crashes and quits, over one store each. Nothing is refused, and no browser's destination stays that was known to
    /// be one while the pipeline still had its record.
    @Test(arguments: UInt64(0) ..< 25)
    func `the store refuses nothing that the pipeline writes`(seed: UInt64) async throws {
        let (flows, store) = try await Self.store()
        var afternoon = PipelineAfternoon(seed: seed)
        try await afternoon.run(over: store, flows)
        let records = try await afternoon.bench(over: store).records()
        #expect(records.count == afternoon.flows.count)
        var remaining = 0
        for flow in afternoon.flows {
            let record = try #require(records[flow.id])
            let program = try #require(afternoon.programs[flow.process])
            if !record.facts.isFarEndNotKept {
                #expect(record.facts.remote == .known(flow.remote))
                #expect(!program.isBrowser || program.isShownBySignature)
                remaining += program.isBrowser ? 1 : 0
            }
        }
        // Where a program only its signature shows to be a browser's went is stored only as far as the counts say.
        #expect(remaining <= afternoon.unsettled)
        Self.checkSessions(afternoon, records)
        #expect(afternoon.refused == 0)
        #expect(afternoon.failed == 0)
        // An address only a browser reached is no destination of the store's. The first row stands for "not kept".
        let kept = Set(records.values.compactMap { record in
            record.facts.isFarEndNotKept ? nil : record.destination
        })
        let stored = try await flows.pool.read { connection in
            try Int.fetchOne(connection, sql: "SELECT count(*) FROM destination WHERE id <> 1")
        }
        #expect(stored == kept.count)
        let broken = try await flows.pool.read { connection in
            try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
        }
        #expect(broken == 0)
    }

    /// Where a session connects is stored only where the session's own row says that it is no browser's, and names the
    /// program that ran when the connection was made. A far end is left out for no other reason than the second.
    private static func checkSessions(_ afternoon: PipelineAfternoon, _ records: [ConnectionID: FlowRecord]) {
        var ofAnotherCopy = 0
        for flow in afternoon.flows {
            guard let record = records[flow.id], let program = record.attribution.rootProgram,
                  let copy = afternoon.copies[flow.id]
            else { continue }
            let isSame = program.path == FlowFact(copy)
            ofAnotherCopy += isSame ? 0 : 1
            if !record.facts.isFarEndNotKept {
                #expect(PipelineProgram.browsers.standing(of: program) == .notABrowser)
                #expect(isSame, "the row has another program than the connection's session had")
            }
        }
        #expect(afternoon.leftOut <= ofAnotherCopy)
    }

    /// They are worth something only if what may go wrong did.
    @Test func `between them the afternoons have every kind of session`() async throws {
        var (leftOut, browsers) = (0, 0)
        var kept: [Bool: Int] = [:]
        for seed in UInt64(0) ..< 8 {
            let (flows, store) = try await Self.store()
            var afternoon = PipelineAfternoon(seed: seed)
            try await afternoon.run(over: store, flows)
            leftOut += afternoon.leftOut
            for (id, record) in try await afternoon.bench(over: store).records() where record.sessionID != nil {
                guard let flow = afternoon.flows.first(where: { $0.id == id }),
                      let program = afternoon.programs[flow.process]
                else { continue }
                browsers += program.isBrowser ? 1 : 0
                kept[program.otherCopy != nil, default: 0] += record.facts.isFarEndNotKept ? 0 : 1
            }
        }
        #expect(leftOut > 5)
        #expect(browsers > 50)
        #expect(kept[true, default: 0] > 10, "of an agent that has two copies of its program")
        #expect(kept[false, default: 0] > 50)
    }
}
