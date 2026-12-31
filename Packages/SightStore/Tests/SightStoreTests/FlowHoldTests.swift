// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(25)))
struct FlowHoldTests {
    private static let original = Made.unrelated
    private static let added = PipelineProgram.browsers

    private static func send(_ stage: PipelineStage, count: Int) async throws {
        stage.set(.browser(20))
        for number in 1 ... count {
            let flow = PipelineFlow(number, .browser(20), at: stage.now, host: PipelineFlow.browsersHost)
            stage.send(.appeared(flow.record()))
        }
        try await stage.pass(5, until: "Waiting to be written with their places") {
            await stage.pipeline.core.queue.items.count == count
        }
    }

    private static func release(_ ticket: FlowHold, on stage: PipelineStage, using list: BrowserList) async throws {
        await stage.pipeline.change(to: list, agents: .none, during: ticket) {}
        // Join this clearing once. If an equal list was skipped there is no writer and no proof.
        await stage.pipeline.commitNow()?.value
        try #require(await stage.pipeline.goOnWriting(after: ticket))
        await stage.pipeline.writeWhatWaits(atMost: .seconds(10))
    }

    private static func gaps(_ store: FlowStore) async throws -> [FlowGapRecord] {
        try await store.observation(over: Made.time(-1) ..< Made.time(100)).gaps.sorted { $0.from < $1.from }
    }

    @Test func `adding a browser while the jobs run clears both the file and the queue without loss`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows, browsers: Self.original)
        try await stage.start()
        try await Self.send(stage, count: 1)
        await stage.pipeline.writeWhatWaits(atMost: .seconds(10))
        #expect(try await store.openConnections().records.first?.facts.isFarEndNotKept == false)

        let stale = HeldWork()
        let reading = Task {
            try await store.readFarEnds { reader in
                let page = try reader.changes(after: 0, limit: 10)
                stale.hold()
                return page
            }
        }
        await stale.arrival()
        let ticket = store.holdWriting()
        stale.letGo()
        await #expect(throws: FlowReadError.clearing(.underWay)) { try await reading.value }
        let next = PipelineFlow(2, .browser(20), at: stage.now, host: PipelineFlow.browsersHost)
        stage.send(.appeared(next.record()))
        try await stage.pass(5, until: "The second opening waits") {
            await stage.pipeline.core.queue.items.count == 1
        }
        #expect(await stage.pipeline.writeWhatWaits(atMost: .seconds(10)))
        #expect(await stage.pipeline.core.isBatchHeld)
        #expect(await !stage.pipeline.goOnWriting(after: ticket))
        try await store.runJobs(at: Made.time(3600))
        #expect(await store.jobs.lastRetained != nil)
        try await FlowStartGateTests.checkTables(store, places: 1)
        #expect(await FarEndRead.places(in: store).isEmpty)
        try await Self.release(ticket, on: stage, using: Self.added)
        #expect(try await store.openConnections().records.map(\.facts.isFarEndNotKept) == [true, true])
        #expect(await stage.pipeline.counts.changesRefused == 0)
        #expect(await stage.pipeline.counts.writesFailed == 0)
        try await FlowStartGateTests.checkTables(store, places: 0)
        _ = try await stage.stop()
        #expect(try await Self.gaps(store).isEmpty)
        #expect(try flows.copiesOfBrowsersHost() == 0)
    }

    @Test func `a new pipeline inherits the hold and an equal list needs its own clearing`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let old = store.holdWriting()
        let stage = PipelineStage(over: store, in: flows, browsers: Self.original)
        try await stage.start()
        #expect(try await store.leftOpen().runs.count == 1)
        try await Self.send(stage, count: 1)
        await stage.pipeline.writeWhatWaits(atMost: .seconds(10))
        #expect(await !stage.pipeline.goOnWriting(after: old))
        await stage.pipeline.change(to: Self.original, agents: .none, during: old) {}
        await stage.pipeline.writeWhatWaits(atMost: .seconds(10))
        let latest = store.holdWriting()
        #expect(await !stage.pipeline.goOnWriting(after: old))
        #expect(await !stage.pipeline.goOnWriting(after: latest))
        #expect(!store.givesFarEnds)
        try await Self.release(latest, on: stage, using: Self.original)
        #expect(try await store.openConnections().records.first?.facts.isFarEndNotKept == false)
        _ = try await stage.stop()
    }

    @Test func `a change taken back while the old clearing is inside the writer`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let store = fixture.store
        let program = try Made.app(PipelineProgram.browserBundle, process: Made.process(4321))
        let stage = PipelineStage(over: store, in: fixture.flows, browsers: Self.original)
        try await stage.start()
        try await fixture.write(MadeFlow(1, program).opened(fixture.looks))
        let writing = HeldWork()
        try await fixture.beforeEachChange(writing.hold)
        let first = store.holdWriting()
        await stage.pipeline.change(to: Self.added, agents: .none, during: first) {}
        await writing.arrival()
        let latest = store.holdWriting()
        await stage.pipeline.change(to: Self.original, agents: .none, during: latest) {}
        #expect(await !stage.pipeline.writeWhatWaits(atMost: .zero))
        #expect(await !stage.pipeline.goOnWriting(after: latest))
        #expect(await !stage.pipeline.goOnWriting(after: first))
        writing.letGo()
        await stage.pipeline.writeWhatWaits(atMost: .seconds(10))
        #expect(!store.givesFarEnds)
        #expect(await !stage.pipeline.goOnWriting(after: first))
        #expect(await stage.pipeline.goOnWriting(after: latest))
        #expect(try await store.openConnections().records.first?.facts.isFarEndNotKept == true)
        _ = try await stage.stop()
    }

    @Test func `a write inside its transaction finishes and the next one is held`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow()
        try await fixture.write(flow.opened(fixture.looks))
        var later = flow
        later.lastSeen += 1
        let update = try later.updated()
        let writing = HeldWork()
        try await fixture.beforeEachChange(writing.hold)
        async let admitted: Void = fixture.write(update)
        await writing.arrival()
        _ = fixture.store.holdWriting()
        writing.letGo()
        try await admitted
        await #expect(throws: FlowSinkError.writeFailed) { try await fixture.write(update) }
        #expect(try await fixture.rows("SELECT last_seen - first_seen FROM flow") == [["1.0"]])
        #expect(!fixture.store.givesFarEnds)
    }
}

extension FlowHoldTests {
    @Test(arguments: [false, true])
    func `a full queue still saves the subscriber loss without moving progress`(stopping: Bool) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(
            over: store, in: flows, browsers: Self.original, limits: FlowLimits(queue: 4, batch: 2)
        )
        try await stage.start()
        let ticket = store.holdWriting()
        stage.clock.advance(by: .seconds(1))
        try await Self.send(stage, count: 3)
        try await stage.reach("The batch is held") { await stage.pipeline.core.isBatchHeld }
        #expect(await !stage.pipeline.core.canRead(.contentFilter))
        let before = try await store.leftOpen().runs
        stage.clock.advance(by: .seconds(9))
        let gap = try #require(ObservationGap(
            from: StoreBench.streamTime(4), to: StoreBench.streamTime(7), reason: .subscriberFellBehind
        ))
        stage.send(.gap(gap))
        stage.send(.resynchronized)
        try await stage.reach("The reader alone wrote the gap") { try await Self.gaps(store).count == 1 }
        let saved = try await Self.gaps(store)
        #expect(saved.first?.reason == .known(.subscriberFellBehind))
        #expect(saved.first?.from == Made.time(4))
        #expect(saved.first?.to == Made.time(7))
        #expect(try await store.leftOpen().runs == before)
        #expect(try await store.leftOpen().connections.isEmpty)

        if stopping {
            let cutoff = Made.time(stage.now)
            _ = try await stage.stop()
            let held = try await Self.gaps(store)
            #expect(held.map(\.reason) == [.known(.fellBehind), .known(.subscriberFellBehind), .known(.fellBehind)])
            #expect(held.map(\.from) == [Made.time(0), Made.time(4), Made.time(7)])
            #expect(held.map(\.to) == [Made.time(4), Made.time(7), cutoff])
            #expect(try await store.leftOpen().runs == before)
            try await Self.restart(flows, after: cutoff)
        } else {
            try await Self.release(ticket, on: stage, using: Self.added)
            try await stage.reach("Resync ended the connections left out") {
                let core = await stage.pipeline.core
                return core.lanes[.contentFilter]?.phase == .live && core.open.flows.isEmpty
            }
            _ = try await stage.stop()
            #expect(try await Self.gaps(store) == saved)
            #expect(try await store.changes(after: 0, limit: 10).records.count == 3)
            try await FlowStartGateTests.checkTables(store, places: 0)
        }
    }

    private static func restart(_ flows: FlowsDatabase, after cutoff: Date) async throws {
        #expect(flows.database.close())
        let database = try await SightDatabase.open(at: flows.database.url)
        defer { database.close() }
        let next = FlowStore(database: database)
        let restarted = PipelineStage(over: next, in: flows, start: .seconds(30))
        try await restarted.start()
        _ = try await restarted.stop()
        let all = try await gaps(next)
        #expect(all.count == 4)
        #expect(all.last?.reason == .known(.notRunning))
        #expect(all.last?.from == cutoff)
        #expect(all.last?.to == Made.time(30))
    }

    @Test func `a process loss leaves the other stream alone and stop subtracts each separately`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        let stage = PipelineStage(over: store, in: flows, sessionSource: .contentFilter)
        try await stage.start()
        try await stage.reach("Both openings were read") { await stage.isAtRest() }
        _ = store.holdWriting()
        stage.clock.advance(by: .seconds(6))
        try stage.missedSessions(#require(ObservationGap(
            from: StoreBench.streamTime(0), to: StoreBench.streamTime(4), reason: .subscriberFellBehind
        )))
        try await stage.reach("The process stream has recorded a loss") { try await Self.gaps(store).count == 1 }
        let loss = try #require(await Self.gaps(store).first)
        #expect(loss.stream == .processes)
        #expect(loss.reason == .known(.subscriberFellBehind))
        #expect(loss.from == Made.time(0))
        #expect(loss.to == Made.time(4))
        _ = try await stage.stop()
        let gaps = try await Self.gaps(store)
        let connections = gaps.filter { $0.stream == .connections }
        #expect(connections.map(\.reason) == [.known(.fellBehind)])
        #expect(connections.first?.from == Made.time(0))
        #expect(connections.first?.to == Made.time(6))
        let processes = gaps.filter { $0.stream == .processes }
        #expect(processes.map(\.reason) == [.known(.subscriberFellBehind), .known(.fellBehind)])
        #expect(processes.last?.from == Made.time(4))
        #expect(processes.last?.to == Made.time(6))
    }

    @Test func `losses alone cross a backward clock correction in both directions`() async throws {
        let time = try await TimedStore.make(aheadBy: 3600)
        _ = await time.bench(nil)
        try await time.pass(minutes: 2)
        time.setWall(aheadBy: 0)
        try await time.pull()
        #expect(time.storeTime == 120)
        #expect(time.pipelineTime == 3720)
        let store = time.store
        let before = try await store.leftOpen()
        _ = store.holdWriting()
        let span = try #require(ObservationGap(
            from: Made.time(3610), to: Made.time(3640), reason: .subscriberFellBehind
        ))
        let gap = try FlowGap(source: .sampling, stream: .connections, gap: span)
        try await store.writeLosses([gap])
        let stored = try await Self.gaps(store)
        #expect(stored.map(\.from) == [Made.time(10)])
        #expect(stored.map(\.to) == [Made.time(40)])
        let after = try await store.leftOpen()
        #expect(after.runs == before.runs)
        #expect(after.losses == [FlowGapRecord(gap)])
    }

    @Test func `only the first failure and recovery are logged around a hold`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let holds = Mutex<[Int]>([])
        let writes = Mutex<[FlowWriteLog.Line]>([])
        let store = FlowStore(
            database: flows.database, classifier: MadeServices.classifier, clock: HandClock(),
            writeLog: FlowWriteLog { _, line in writes.withLock { $0.append(line) } },
            logHold: { number in holds.withLock { $0.append(number) } }
        )
        let stage = PipelineStage(over: store, in: flows, browsers: Self.original)
        try await stage.start()
        try await Self.send(stage, count: 1)
        try await flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TEMP TRIGGER missing BEFORE INSERT ON flow BEGIN DELETE FROM absent; END
            """)
        }
        stage.watched.expectFailures.withLock { $0 = true }
        await stage.pipeline.writeWhatWaits(atMost: .seconds(10))
        try await stage.pass(35, until: "Three writes failed") { await stage.pipeline.consecutiveFailures == 3 }
        let first = store.holdWriting()
        for _ in 1 ... 9 {
            store.failedAttempt(first)
        }
        #expect(store.holdAttempts == 9)
        #expect(holds.withLock(\.self) == [0])
        let latest = store.holdWriting()
        store.failedAttempt(first)
        #expect(store.holdAttempts == 9)
        for _ in 1 ... 4 {
            store.failedAttempt(latest)
        }
        #expect(holds.withLock(\.self) == [0, 10])
        #expect(store.holdAttempts == 13)
        try await stage.pass(20, until: "The retry is held") { await stage.pipeline.core.isBatchHeld }
        #expect(await stage.pipeline.counts.writesFailed == 3)
        #expect(writes.withLock(\.self) == [.failed(ResultCode.SQLITE_ERROR.rawValue)])
        try await flows.pool.write { try $0.execute(sql: "DROP TRIGGER missing") }
        stage.watched.expectFailures.withLock { $0 = false }
        try await Self.release(latest, on: stage, using: Self.original)
        #expect(store.holdAttempts == nil)
        #expect(await stage.pipeline.consecutiveFailures == 0)
        #expect(await stage.pipeline.recoveries == 1)
        #expect(writes.withLock(\.self) == [.failed(ResultCode.SQLITE_ERROR.rawValue), .recovered(3)])
        _ = try await stage.stop()
    }
}
