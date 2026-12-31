// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// A compaction never fills a disk that has no room for it, and one that failed leaves nothing behind (store.md §15.8).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct FlowCompactionRoomTests {
    private static let browser = Made.appKey("/Applications/Browser.app")
    private static let interval = FlowStore.compactionInterval

    /// Has a compaction owed for what was cleared.
    private static func clear(_ number: UInt8 = 1, in fixture: FlowStoreFixture) async throws {
        let process = try Made.process(4242)
        let helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        let final = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
        let flow = try MadeFlow.exact(number, helper)
        try await fixture.write(flow.opened(fixture.exact))
        try await fixture.write(flow.revised(final, keepsFarEnd: false))
    }

    /// Two copies of every page in use, one of them with the log's headers, and 16 MB.
    private static func needed(_ fixture: FlowStoreFixture) async throws -> Int64 {
        let used = "(SELECT page_count FROM pragma_page_count) - (SELECT freelist_count FROM pragma_freelist_count)"
        return try await Int64(fixture.number("SELECT \(used)")) * (2 * 4096 + 24) + 16 * 1024 * 1024
    }

    /// The files as a crash at this moment leaves them.
    private static func crash(_ fixture: FlowStoreFixture, into folder: TemporaryFolder) throws -> URL {
        let url = fixture.flows.database.url
        return try CrashTests.copy(url, walLength: CrashTests.walSize(url), to: folder, name: "Crashed.sqlite")
    }

    private static func mark(_ database: SightDatabase) async throws -> CompactionReason? {
        try await database.pool.read(SightDatabase.owedCompaction)
    }

    // MARK: - No room

    @Test func `one is begun only when there is room for a copy of the file and for the log`() async throws {
        let rebuilds = Rebuilds()
        let disk = MadeRoom(free: 0)
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: rebuilds.run, room: disk.room)
        try await Self.clear(in: fixture)
        // What was deleted takes no room in the copy.
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "CREATE TABLE gone (bytes BLOB)")
            try connection.execute(sql: "INSERT INTO gone VALUES (zeroblob(1000000))")
            try connection.execute(sql: "DROP TABLE gone")
        }
        #expect(try await fixture.number("SELECT freelist_count FROM pragma_freelist_count") > 200)
        let needed = try await Self.needed(fixture)
        for free in [0, needed - 1] {
            disk.free(free)
            #expect(await fixture.store.compactIfOwed() == .failed(.noRoom))
            #expect(await fixture.store.compaction == .failed(.noRoom))
        }
        #expect(rebuilds.runs == 0, "neither was begun")
        #expect(try await Self.mark(fixture.flows.database) == .cleared)
        disk.free(needed)
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(rebuilds.runs == 1)
    }

    @Test func `where nothing says how much room there is, it is tried`() async throws {
        let rebuilds = Rebuilds()
        let fixture = try await FlowStoreFixture.make(
            clock: HandClock(), rebuild: rebuilds.run, room: MadeRoom(free: nil).room
        )
        try await Self.clear(in: fixture)
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(rebuilds.runs == 1)
    }

    /// The far ends a scrub cleared must not stay in the log for want of room for the rest.
    @Test func `without room the log is emptied all the same`() async throws {
        let disk = MadeRoom(free: 0)
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), room: disk.room)
        for batch in try LongDay(fixture).batches(500) {
            try await fixture.store.write(batch)
        }
        #expect(try LongDay.copies(in: fixture).log.hosts > 0, "or the test shows nothing")
        // Once the file is what a scrub needs at the most, and a compaction needs it twice.
        try await disk.free(Int64(fixture.number("PRAGMA page_count")) * (4096 + 24) + DiskRoom.spare)
        let result = try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(result == FlowScrubResult(connections: 400, compaction: .failed(.noRoom)))
        #expect(try CrashTests.walSize(fixture.flows.database.url) == 0)
    }

    @Test func `the log takes no more than was asked for it`() async throws {
        let size = Mutex(0)
        let url = Mutex<URL?>(nil)
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: { connection in
            try SightDatabase.rebuild(connection)
            let written = try url.withLock(\.self).map(CrashTests.walSize) ?? 0
            size.withLock { $0 = written }
        })
        url.withLock { $0 = fixture.flows.database.url }
        for batch in try LongDay(fixture).batches(500) {
            try await fixture.store.write(batch)
        }
        try await Self.clear(200, in: fixture)
        await fixture.flows.database.emptyLog()
        let pages = try await fixture.number("SELECT page_count FROM pragma_page_count")
        #expect(await fixture.store.compactIfOwed() == .done)
        let log = size.withLock(\.self)
        #expect(log > pages * 2048, "or nothing was measured")
        #expect(log <= pages * (4096 + 24) + Int(DiskRoom.spare))
    }

    @Test func `the room of a real disk is known`() throws {
        let folder = try TemporaryFolder()
        let free = try #require(DiskRoom(at: folder.url.appending(path: "Sight.sqlite")).free())
        #expect(free > 0)
    }

    // MARK: - When it is tried again

    @Test func `one owed by age that has no room asks once a day and begins none`() async throws {
        let clock = HandClock()
        let rebuilds = Rebuilds()
        let disk = MadeRoom(free: 0)
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run, room: disk.room)
        try await fixture.runDay(at: 35 * FlowStoreFixture.day)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: Self.interval)
        for day in 1 ... 5 {
            #expect(await eventually { clock.waiting == [.seconds(86400)] })
            #expect(disk.asked == day)
            #expect(await fixture.store.compaction == .failed(.noRoom))
            clock.advance(by: .seconds(86399))
            #expect(clock.waiting == [.seconds(1)])
            try await fixture.runDay(at: (35 + Double(day)) * FlowStoreFixture.day)
            #expect(clock.waiting == [.seconds(1)], "a write does not begin the wait again")
            clock.advance(by: .seconds(1))
        }
        #expect(rebuilds.runs == 0)
        #expect(await eventually { clock.waiting == [.seconds(86400)] })

        // What is cleared meanwhile does not wait for that.
        try await Self.clear(in: fixture)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: .seconds(300))
        try await fixture.runDay(at: 41 * FlowStoreFixture.day)
        #expect(clock.waiting == [.seconds(300)], "nor does a write begin this one again")
        disk.free(nil)
        clock.advance(by: .seconds(300))
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        #expect(rebuilds.runs == 1)
        #expect(clock.waiting.isEmpty)
    }

    /// The rebuild is done and only the log is still to be emptied.
    @Test func `what is left of one asks for no room`() async throws {
        let rebuilds = Rebuilds()
        let disk = MadeRoom(free: nil)
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: rebuilds.run, room: disk.room)
        try await Self.clear(in: fixture)
        let reader = try DatabasePool(path: fixture.flows.database.url.path(percentEncoded: false))
        var snapshot: DatabaseSnapshot? = try reader.makeSnapshot()
        _ = try await snapshot?.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM flow") }
        #expect(await fixture.store.compactIfOwed() == .failed(.busy))
        snapshot = nil
        try reader.close()
        disk.free(0)
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(rebuilds.runs == 1)
        #expect(disk.asked == 1)
    }

    // MARK: - After one that failed

    @Test func `one that failed part-way leaves no log behind, and the next is owed as if none had`() async throws {
        let fails = Mutex(true)
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: { connection in
            try SightDatabase.rebuild(connection)
            if fails.withLock(\.self) {
                throw DatabaseError(resultCode: .SQLITE_FULL)
            }
        })
        try await Self.clear(1, in: fixture)
        #expect(await fixture.store.compactIfOwed() == .failed(.noRoom))
        #expect(try CrashTests.walSize(fixture.flows.database.url) == 0)
        fails.withLock { $0 = false }
        #expect(await fixture.store.compactIfOwed() == .done)
        try await Self.clear(2, in: fixture)
        #expect(await fixture.store.compaction == .owed, "nothing failed since")
        #expect(await eventually { clock.waiting == [Self.interval] })
    }

    // MARK: - At a start

    @Test func `a start without room begins none, empties the log, and tries later`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        try await Self.clear(in: fixture)
        try await fixture.open([MadeFlow.seen(2, at: 5)])
        let folder = try TemporaryFolder()
        let crashed = try Self.crash(fixture, into: folder)
        let rebuilds = Rebuilds()
        let disk = MadeRoom(free: 0)
        let database = try await SightDatabase.open(at: crashed, rebuild: rebuilds.run, room: disk.room)
        defer { database.close() }
        #expect(database.compactionAtStart == .failed(.noRoom))
        #expect(rebuilds.runs == 0)
        #expect(disk.asked == 1)
        #expect(try CrashTests.walSize(crashed) == 0)
        #expect(try await Self.mark(database) == .cleared)
        let clock = HandClock()
        let store = FlowStore(database: database, clock: clock, rebuild: rebuilds.run, room: disk.room)
        try await store.scrubFarEnds(of: Made.unrelated)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: Self.interval)
        #expect(await eventually { clock.waiting == [Self.interval * 2] }, "the start was the first that failed")
    }

    /// The file is rebuilt, but the log still holds what was cleared, and the next start must know.
    @Test func `a start that could not empty the log leaves the mark`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        try await Self.clear(in: fixture)
        let folder = try TemporaryFolder()
        let crashed = try Self.crash(fixture, into: folder)
        let reader = try DatabasePool(path: crashed.path(percentEncoded: false))
        var snapshot: DatabaseSnapshot? = try reader.makeSnapshot()
        _ = try await snapshot?.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM flow") }
        let database = try await SightDatabase.open(at: crashed)
        #expect(database.compactionAtStart == .failed(.busy))
        #expect(try await Self.mark(database) == .cleared)
        database.close()
        snapshot = nil
        try reader.close()
        let again = try await SightDatabase.open(at: crashed)
        defer { again.close() }
        #expect(again.compactionAtStart == .done)
        #expect(try await Self.mark(again) == nil)
    }
}
