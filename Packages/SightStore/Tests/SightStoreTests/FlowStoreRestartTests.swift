// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// A compaction still owed when Sight stopped without an orderly quit runs when the database is next opened (store.md
/// §15.8).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct FlowStoreRestartTests {
    private static let browser = Made.appKey("/Applications/Browser.app")

    /// Opens a connection as a helper's and says, in a second batch, that it is the browser's.
    private static func browserRevealed(
        in fixture: FlowStoreFixture,
        isKept: Bool = true
    ) throws -> (opened: FlowBatch, revised: FlowBatch) {
        let process = try Made.process(4242)
        let helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        let final = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
        let flow = try MadeFlow.exact(1, helper)
        return try (
            FlowBatch(changes: [flow.opened(fixture.exact, farEndNotKept: !isKept)]),
            FlowBatch(changes: [flow.revised(final, keepsFarEnd: false)])
        )
    }

    /// The database's files as a crash at this moment leaves them, in a folder of their own.
    private static func crash(_ fixture: FlowStoreFixture, into folder: TemporaryFolder) throws -> URL {
        let url = fixture.flows.database.url
        return try CrashTests.copy(url, walLength: CrashTests.walSize(url), to: folder, name: "Crashed.sqlite")
    }

    /// Leaves copies of the browser's host on free pages of the file, as SQLite leaves some when a page is split. How
    /// many a day leaves by itself hangs on the order of its writes, and may be none.
    private static func leaveCopies(in fixture: FlowStoreFixture) async throws {
        _ = try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA secure_delete = OFF")
            try connection.execute(sql: "CREATE TABLE stray (host TEXT)")
            for _ in 0 ..< 500 {
                try connection.execute(sql: "INSERT INTO stray VALUES (?)", arguments: [LongDay.host])
            }
            try connection.execute(sql: "DROP TABLE stray")
            try connection.execute(sql: "PRAGMA secure_delete = ON")
            return try connection.checkpoint(.truncate)
        }
    }

    private static func isMarked(_ database: SightDatabase) async throws -> Bool {
        try await database.pool.read(SightDatabase.owedCompaction) != nil
    }

    @Test func `after a crash the next start leaves no byte of where a browser revealed late went`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        for batch in try LongDay(fixture, .revised).batches(6000) {
            try await fixture.store.write(batch)
        }
        #expect(await fixture.store.compaction == .owed)
        try await Self.leaveCopies(in: fixture)
        let folder = try TemporaryFolder()
        let crashed = try Self.crash(fixture, into: folder)
        #expect(try LongDay.copies(in: crashed).file.hosts > 100, "or the test shows nothing")

        let rebuilds = Rebuilds()
        let database = try await SightDatabase.open(at: crashed, rebuild: rebuilds.run)
        #expect(database.compactionAtStart == .done)
        #expect(rebuilds.runs == 1)
        let after = try LongDay.copies(in: crashed)
        #expect(after.file == .none)
        #expect(after.log == .none)
        #expect(try await !Self.isMarked(database))
        #expect(await FlowStore(database: database).compaction == .notOwed)
        let (cleared, integrity) = try await database.pool.read { connection in
            try (
                Int.fetchOne(connection, sql: "SELECT count(*) FROM flow WHERE remote_unknown = 3"),
                String.fetchAll(connection, sql: "PRAGMA integrity_check")
            )
        }
        #expect(cleared == 4800)
        #expect(integrity == ["ok"])
        database.close()

        let again = try await SightDatabase.open(at: crashed, rebuild: rebuilds.run)
        defer { again.close() }
        #expect(again.compactionAtStart == .notOwed)
        #expect(rebuilds.runs == 1, "the next start has nothing to do")
    }

    /// The moment between the transaction and the emptying of the log, which the store closes at once when it lives on.
    @Test func `a crash before the log was emptied leaves nothing after the next start either`() async throws {
        let fixture = try await FlowStoreFixture.make()
        for batch in try LongDay(fixture, .revised).batches(500) {
            try await fixture.flows.pool.write { connection in
                var writer = try FlowWriter(connection, memory: FlowMemory(browsers: Made.list([])))
                try writer.write(batch)
            }
        }
        let folder = try TemporaryFolder()
        let crashed = try Self.crash(fixture, into: folder)
        #expect(try LongDay.copies(in: crashed).log.hosts > 0, "or the test shows nothing")
        let database = try await SightDatabase.open(at: crashed)
        defer { database.close() }
        let after = try LongDay.copies(in: crashed)
        #expect(after.file == .none)
        #expect(after.log == .none)
    }

    @Test func `a crash between a scrub and its compaction leaves nothing after the next start`() async throws {
        let rebuilds = Rebuilds()
        rebuilds.fail(.SQLITE_IOERR)
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: rebuilds.run)
        for batch in try LongDay(fixture).batches(6000) {
            try await fixture.store.write(batch)
        }
        try await fixture.store.scrubFarEnds(of: [Self.browser])
        let folder = try TemporaryFolder()
        let crashed = try Self.crash(fixture, into: folder)
        let before = try LongDay.copies(in: crashed)
        #expect(before.file != .none || before.log != .none, "or the test shows nothing")
        let database = try await SightDatabase.open(at: crashed)
        defer { database.close() }
        let after = try LongDay.copies(in: crashed)
        #expect(after.file == .none)
        #expect(after.log == .none)
    }

    @Test func `a start that cannot compact opens all the same, says so, and tries again`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let batches = try Self.browserRevealed(in: fixture)
        try await fixture.store.write(batches.opened)
        try await fixture.store.write(batches.revised)
        let folder = try TemporaryFolder()
        let crashed = try Self.crash(fixture, into: folder)

        let rebuilds = Rebuilds()
        rebuilds.fail(.SQLITE_FULL)
        let database = try await SightDatabase.open(at: crashed, rebuild: rebuilds.run)
        defer { database.close() }
        let clock = HandClock()
        let store = FlowStore(database: database, clock: clock, rebuild: rebuilds.run)
        #expect(await store.compaction == .failed(.noRoom))
        #expect(try await Self.isMarked(database))
        try await store.scrubFarEnds(of: Made.unrelated)
        _ = try await store.openRun(FlowStoreFixture.looksRun)
        #expect(await eventually { clock.waiting == [FlowStore.compactionInterval] })
        rebuilds.fail(nil)
        clock.advance(by: FlowStore.compactionInterval)
        #expect(await eventually { await store.compaction == .notOwed })
        #expect(rebuilds.runs == 2)
        #expect(try await !Self.isMarked(database))
    }

    /// The mark is written with what it stands for, or not at all.
    @Test func `only a batch that was kept and cleared something marks the database`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let database = fixture.flows.database
        #expect(try await !Self.isMarked(database), "a new database")
        let batches = try Self.browserRevealed(in: fixture)
        try await fixture.store.write(batches.opened)
        #expect(try await !Self.isMarked(database), "nothing was cleared")
        let refused = try FlowBatch(changes: batches.revised.changes + [MadeFlow(9).updated()])
        await #expect(throws: FlowSinkError.refused) { try await fixture.store.write(refused) }
        #expect(try await !Self.isMarked(database), "the batch was refused")
        #expect(await fixture.store.compaction == .notOwed)
        try await fixture.store.write(batches.revised)
        #expect(try await Self.isMarked(database))
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(try await !Self.isMarked(database), "the files were rebuilt")

        let held = try await FlowStoreFixture.make(clock: HandClock())
        let withheld = try Self.browserRevealed(in: held, isKept: false)
        try await held.store.write(withheld.opened)
        try await held.store.write(withheld.revised)
        #expect(try await !Self.isMarked(held.flows.database), "there was no far end to clear")
    }
}
