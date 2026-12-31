// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Reopen the file itself. Nothing in the next store remembers which clearing the old one owed.
@Suite(.timeLimit(.minutes(10)))
struct FlowStartGateTests {
    private static let list = PipelineProgram.browsers
    private static let empty = BrowserList(bundlePaths: [], signatures: [])

    private static func stored() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let app = try Made.app(PipelineProgram.browserBundle, process: Made.process(4230))
        try await fixture.write(MadeFlow(1, app).opened(fixture.looks))
        try await fixture.store.runJobs(at: Made.time(60))
        try await checkTables(fixture.store, places: 1)
        return fixture
    }

    static func checkTables(_ store: FlowStore, places: Int) async throws {
        let statements = [
            """
            SELECT count(*) FROM flow WHERE destination IS NOT 1
              OR remote_address IS NOT NULL OR local_address IS NOT NULL OR host IS NOT NULL
            """,
            "SELECT count(*) FROM destination WHERE id <> 1",
            "SELECT count(*) FROM contact",
            "SELECT count(*) FROM flow_minute WHERE destination IS NOT 1",
        ]
        try await store.database.pool.read { connection in
            for sql in statements {
                let count = try Int.fetchOne(connection, sql: sql)
                #expect(count == places, "\(sql)")
            }
        }
    }

    private static func closed(_ store: FlowStore, run: FlowRunID) async throws {
        let before = try await FlowStoreFixture.rows("SELECT * FROM flow_progress", in: store.database)
        try await store.runJobs(at: Made.time(86400))
        #expect(await store.jobs.lastRetained == nil)
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await store.openRun(FlowStoreFixture.looksRun) }
        let batch = try FlowBatch(changes: [MadeFlow(2).opened(run)])
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await store.write(batch) }
        #expect(try await FlowStoreFixture.rows("SELECT * FROM flow_progress", in: store.database) == before)
        for read in FarEndRead.allCases {
            await #expect(throws: FlowReadError.self) { try await read.places(in: store) }
        }
        #expect(await store.isClearingOwed())
        try await checkTables(store, places: 1)
    }

    private static func restart(_ fixture: FlowStoreFixture, copy: URL? = nil, emptyList: Bool = false) async throws {
        let file = copy ?? fixture.flows.database.url
        #expect(fixture.flows.database.close())
        let database = try await SightDatabase.open(at: file)
        defer { database.close() }
        let store = FlowStore(database: database)
        if emptyList {
            await #expect(throws: FlowSinkError.browsersNotNamed) { try await store.scrubFarEnds(of: empty) }
            #expect(await !store.finishClearing())
        }
        try await closed(store, run: fixture.looks)
        try await store.scrubFarEnds(of: list)
        try await store.runJobs(at: Made.time(86400))
        #expect(await store.jobs.lastRetained != nil)
        try await checkTables(store, places: 0)
        let row = try #require(await store.openConnections().records.first)
        #expect(row.facts.isFarEndNotKept)
        #expect(row.firstContact.forActor == .unknown(.notKept))
        let run = try await store.openRun(FlowStoreFixture.looksRun)
        try await store.write(FlowBatch(changes: [MadeFlow(2).opened(run)]))
    }

    @Test func `quit during a hold`() async throws {
        let fixture = try await Self.stored()
        _ = fixture.store.holdWriting()
        await fixture.store.prepareToQuit(rebuilding: false)
        try await Self.restart(fixture)
    }

    @Test func `quit during the clearing transaction`() async throws {
        let fixture = try await Self.stored()
        let writing = HeldWork()
        let folder = try TemporaryFolder()
        let file = fixture.flows.database.url
        try await fixture.beforeEachChange(writing.hold)
        async let clearing = fixture.store.scrubFarEnds(of: Self.list)
        await writing.arrival()
        let copy = Result { try CrashTests.copy(
            file,
            walLength: CrashTests.walSize(file),
            to: folder,
            name: "cut.sqlite"
        ) }
        writing.letGo()
        #expect(try await clearing.connections == 1)
        try await Self.restart(fixture, copy: copy.get())
    }

    @Test func `the list changed and cannot be read on the next start`() async throws {
        let fixture = try await Self.stored()
        let hold = fixture.store.holdWriting()
        fixture.store.failedAttempt(hold)
        try await Self.restart(fixture)
    }

    @Test func `empty list on the next start`() async throws {
        try await Self.restart(Self.stored(), emptyList: true)
    }

    @Test func `moving an unsettled run back before this start preserves the clearing and the gate`() async throws {
        let first = try await TimedStore.make(aheadBy: 3600)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 5)
        let left = try #require(await first.store.unfinishedRuns().first)
        let read = left.progress.readThrough
        let ended = try FlowRunProgress(run: left.id, of: left.run, readThrough: read, latestLook: nil, ended: read)
        try await first.store.write(FlowBatch(runs: [ended]))
        #expect(try await first.number("SELECT count(*) FROM flow WHERE destination > 1") == 1)
        first.setWall(aheadBy: 0)
        let second = try await first.relaunched(after: 60, clearing: false)
        try await second.pass(minutes: 10)
        #expect(try #require(await second.times("started", of: "flow_run")[0][0]) < 360)
        #expect(!second.store.givesFarEnds)
        #expect(await FarEndRead.places(in: second.store).isEmpty)
        try await second.store.scrubFarEnds(of: Made.list([Made.appKey()]))
        try await Self.checkTables(second.store, places: 0)
        #expect(try await second.store.openConnections().records.first?.facts.isFarEndNotKept == true)
    }

    @Test func `a second handle cannot bypass a hold or reopen with an empty list`() async throws {
        let fixture = try await Self.stored()
        let other = FlowStore(database: fixture.flows.database)
        try await other.scrubFarEnds(of: Made.unrelated)
        _ = fixture.store.holdWriting()
        let batch = try FlowBatch(changes: [MadeFlow(2).opened(fixture.looks)])
        await #expect(throws: FlowSinkError.writeFailed) { try await other.write(batch) }
        #expect(await FarEndRead.places(in: other).isEmpty)
        await #expect(throws: FlowSinkError.browsersNotNamed) { try await other.scrubFarEnds(of: Self.empty) }
        #expect(await !other.finishClearing())
        try await Self.checkTables(other, places: 1)
    }
}
