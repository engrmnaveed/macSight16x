// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Synchronization
import Testing

/// When the flow store's jobs run, how much of them at a time, and what is left when one is cut off (store.md §15.10).
struct FlowJobTests {
    private static let rolled = "SELECT ifnull(rolled_through_rev, 0) FROM flow_progress"
    private static let rollUps = [
        "SELECT * FROM flow_minute ORDER BY minute, actor, destination", "SELECT * FROM flow_hour ORDER BY hour, actor",
    ]

    /// An identifier for a connection by a number that may be large.
    private static func id(_ number: Int) -> ConnectionID {
        let low = withUnsafeBytes(of: UInt64(number).bigEndian, Array.init)
        return ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, low[1], low[2], low[3], low[4], low[5], low[6], low[7]
        )))
    }

    /// Opens some connections, each some seconds after the one before.
    private static func open(_ count: Int, every seconds: Double, in fixture: FlowStoreFixture) async throws {
        try await fixture.store.write(FlowBatch(changes: (1 ... count).map { number in
            var flow = try MadeFlow.seen(1, at: Double(number - 1) * seconds, to: UInt8(number % 200))
            flow.identifier = id(number)
            return try flow.opened(fixture.looks)
        }))
    }

    // MARK: - When

    @Test func `the roll-ups are due every quarter of an hour, and ten minutes after a failure`() {
        func isDue(_ time: Double, rolledUp: Double? = nil, failed: Double? = nil, isRunning: Bool = false) -> Bool {
            var schedule = FlowJobSchedule()
            if let rolledUp {
                schedule.rolledUp(at: Made.time(rolledUp))
            }
            if let failed {
                schedule.failed(at: Made.time(failed))
            }
            schedule.isRunning = isRunning
            return schedule.isRollUpDue(at: Made.time(time))
        }
        #expect(isDue(0))
        #expect(!isDue(0, isRunning: true))
        #expect(!isDue(899, rolledUp: 0) && isDue(900, rolledUp: 0))
        #expect(!isDue(599, failed: 0) && isDue(600, failed: 0))
        #expect(!isDue(1000, rolledUp: 0, failed: 500) && !isDue(1100, rolledUp: 500, failed: 0))
        // Set back, a clock says nothing of how long it was.
        #expect(isDue(-1, rolledUp: 0) && isDue(-1, failed: 0))
    }

    @Test func `the job runs when it is due, and not in between`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(1, every: 1, in: fixture)
        try await fixture.store.runJobs(at: Made.time(60))
        #expect(try await fixture.rows(Self.rolled) == [["1"]])
        try await fixture.write(MadeFlow(2).opened(fixture.looks))
        try await fixture.store.runJobs(at: Made.time(959))
        #expect(try await fixture.rows(Self.rolled) == [["1"]])
        try await fixture.store.runJobs(at: Made.time(960))
        #expect(try await fixture.rows(Self.rolled) == [["2"]])
    }

    // MARK: - How much at a time

    /// One step: what it reached, and whether that was everything.
    private static func step(_ fixture: FlowStoreFixture) async throws -> (reached: String?, isAll: Bool) {
        let isAll = try await fixture.flows.pool.write { connection in
            var rollUps = try FlowRollUps(connection, classifier: MadeServices.classifier)
            return try rollUps.step()
        }
        return try await (fixture.rows(rolled).first?.first, isAll)
    }

    @Test func `a step takes two thousand changes at the most`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(2001, every: 0.01, in: fixture)
        #expect(try await Self.step(fixture) == ("2000", false))
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["2001"]], "a minute is whole")
        #expect(try await Self.step(fixture) == ("2001", true))
    }

    @Test func `a step touches twelve hours at the most`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(13, every: 3600, in: fixture)
        #expect(try await Self.step(fixture) == ("12", false))
        #expect(try await fixture.rows("SELECT count(*) FROM flow_hour") == [["12"]])
        #expect(try await Self.step(fixture) == ("13", true))
        #expect(try await Self.step(fixture) == ("13", true), "nothing is left")
    }

    @Test func `a call makes ten transactions at the most, and the next goes on without waiting`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(125, every: 3600, in: fixture)
        try await fixture.store.runJobs(at: Made.time(0))
        #expect(try await fixture.rows(Self.rolled) == [["120"]])
        try await fixture.store.runJobs(at: Made.time(60))
        #expect(try await fixture.rows(Self.rolled) == [["125"]])
        #expect(try await fixture.rows("SELECT count(*), sum(connections) FROM flow_hour") == [["125", "125"]])
    }

    /// The app calls once a minute, and a long write may keep one call for longer than that. Here someone else's write
    /// holds the first until the second is over. Did the second not turn back, the two would take more than ten
    /// transactions between them.
    @Test func `a call that comes while one is at work does nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let store = fixture.store
        try await Self.open(125, every: 3600, in: fixture)
        let isSecondOver = Mutex(false)
        let release = DispatchSemaphore(value: 0)
        let held = AsyncStream<Void>.makeStream()
        let holder = Task {
            try await fixture.flows.pool.write { _ in
                held.continuation.finish()
                release.wait()
            }
        }
        for await _ in held.stream {}
        let first = Task { try await store.runJobs(at: Made.time(0)) }
        while await !store.jobs.isRunning {
            await Task.yield()
        }
        let second = Task {
            defer { isSecondOver.withLock { $0 = true } }
            try await store.runJobs(at: Made.time(0))
        }
        for _ in 0 ..< 1_000_000 where !isSecondOver.withLock(\.self) {
            await Task.yield()
        }
        release.signal()
        try await holder.value
        try await first.value
        try await second.value
        #expect(try await fixture.rows(Self.rolled) == [["120"]])
        #expect(await !store.jobs.isRunning)
    }

    /// No clock gives such a time. It must not keep the job from everything after it.
    @Test func `a connection at an impossible time is passed over`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(3, every: 60, in: fixture)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "UPDATE flow SET first_seen = -1e300 WHERE rev = 2")
        }
        try await fixture.store.runJobs(at: Made.time(900))
        #expect(try await fixture.rows(Self.rolled) == [["3"]])
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["2"]])
    }

    // MARK: - Cut off

    @Test func `a cancelled task does no more of it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(1, every: 1, in: fixture)
        let task = Task { [store = fixture.store] in
            while !Task.isCancelled {
                await Task.yield()
            }
            try await store.runJobs(at: Made.time(0))
        }
        task.cancel()
        try await task.value
        #expect(try await fixture.rows(Self.rolled) == [["0"]])
        try await fixture.store.runJobs(at: Made.time(0))
        #expect(try await fixture.rows(Self.rolled) == [["1"]])
    }

    @Test func `on a full disk a step leaves nothing, and is tried again after ten minutes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(1500, every: 5, in: fixture)
        let before = try await fixture.contents()
        try await fixture.flows.pool.write { connection in
            let pages = try Int.fetchOne(connection, sql: "PRAGMA page_count") ?? 0
            try connection.execute(sql: "PRAGMA max_page_count = \(pages + 2)")
        }
        await #expect(throws: FlowSinkError.writeFailed) { try await fixture.store.runJobs(at: Made.time(0)) }
        #expect(try await fixture.contents() == before)
        try await fixture.flows.pool.write { try $0.execute(sql: "PRAGMA max_page_count = 1000000") }
        try await fixture.store.runJobs(at: Made.time(599))
        #expect(try await fixture.contents() == before, "it waits")
        try await fixture.store.runJobs(at: Made.time(600))
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["1500"]])
    }

    @Test func `a closed store says so`() async throws {
        let fixture = try await FlowStoreFixture.make()
        fixture.flows.database.close()
        await #expect(throws: FlowSinkError.notOpen) { try await fixture.store.runJobs(at: Made.time(0)) }
    }

    /// Cuts the log inside each of the job's three transactions. A copy opens as it was after one of them, and the job
    /// then ends where the uninterrupted one did.
    @Test func `a job cut off by a crash leaves whole steps, and the next start ends as if it had not been`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await Self.open(300, every: 420, in: fixture)
        let url = fixture.flows.database.url
        _ = try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        try await fixture.store.runJobs(at: Made.time(0))
        let end = try CrashTests.walSize(url)
        var expected: [[[String]]] = []
        for sql in Self.rollUps {
            try await expected.append(fixture.rows(sql))
        }
        #expect(expected[1].count == 35, "35 hours, so three steps")

        let copies = try TemporaryFolder()
        var reached: Set<Int64> = []
        for part in 0 ... 12 {
            let copy = try CrashTests.copy(url, walLength: end * part / 12, to: copies, name: "cut-\(part).sqlite")
            let database = try await SightDatabase.open(at: copy)
            let (through, counted, whole) = try await database.pool.read { connection in
                let through = try Int64.fetchOne(connection, sql: Self.rolled) ?? -1
                return try (
                    through,
                    Int64.fetchOne(connection, sql: "SELECT ifnull(sum(connections), 0) FROM flow_minute"),
                    String.fetchAll(connection, sql: "PRAGMA integrity_check")
                )
            }
            reached.insert(through)
            #expect(counted == through && whole == ["ok"], "part \(part)")
            let store = FlowStore(database: database)
            try await store.runJobs(at: Made.time(0))
            for (sql, rows) in zip(Self.rollUps, expected) {
                #expect(try await FlowStoreFixture.rows(sql, in: database) == rows, "part \(part)")
            }
            database.close()
        }
        #expect(reached.count == 4, "each step was cut into: \(reached.sorted())")
    }
}
