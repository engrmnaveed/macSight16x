// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// What waits for a compaction and what does not: reads, writes, a start and a quit (store.md §15.8).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct FlowCompactionHoldTests {
    private static let browser = Made.appKey("/Applications/Browser.app")
    private static let interval = FlowStore.compactionInterval

    /// Opens a connection as a helper's and revises it to the browser, so that one is owed for what was cleared.
    private static func reviseToBrowser(_ number: UInt8, in fixture: FlowStoreFixture) async throws {
        let process = try Made.process(4242)
        let helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        let final = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
        let flow = try MadeFlow.exact(number, helper)
        try await fixture.write(flow.opened(fixture.exact))
        try await fixture.write(flow.revised(final, keepsFarEnd: false))
    }

    /// A store whose day's work made one owed for age alone, with what waits for it.
    private static func owedByAge(
        _ clock: HandClock,
        rebuild: @escaping SightDatabase.Rebuild
    ) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuild)
        try await fixture.runDay(at: 35 * FlowStoreFixture.day)
        #expect(await fixture.store.compaction == .owed)
        #expect(await eventually { clock.waiting == [interval] })
        return fixture
    }

    private static func mark(_ database: SightDatabase) async throws -> CompactionReason? {
        try await database.pool.read(SightDatabase.owedCompaction)
    }

    // MARK: - Reads and writes

    @Test func `reads go on while the files are rebuilt, and a write waits`() async throws {
        let hold = Hold()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: hold.rebuild)
        try await Self.reviseToBrowser(1, in: fixture)
        async let outcome = fixture.store.compactIfOwed()
        #expect(await eventually { hold.isInside })
        #expect(try await fixture.store.changes(after: 0, limit: 10).records.count == 1)
        async let written: Void = fixture.open([MadeFlow.seen(2, at: 5)])
        #expect(try await fixture.store.changes(after: 0, limit: 10).records.count == 1)
        #expect(hold.isInside, "or the reads waited for it")
        hold.letGo()
        #expect(await outcome == .done)
        try await written
        #expect(try await fixture.store.changes(after: 0, limit: 10).records.count == 2)
    }

    /// The rebuilt file has what a write after it cleared, or its log has.
    @Test func `what is cleared between the rebuild and the emptying of the log is still owed one`() async throws {
        let rebuilds = Rebuilds()
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run)
        try await Self.reviseToBrowser(1, in: fixture)
        let database = fixture.flows.database
        let reading = Hold()
        async let read: Void = reading.read(database)
        #expect(await eventually { reading.isInside })
        async let first = fixture.store.compactIfOwed()
        #expect(await eventually { rebuilds.runs == 1 })
        async let revised: Void = Self.reviseToBrowser(2, in: fixture)
        #expect(await eventually { database.debt.withLock(\.asked) == 2 }, "the log is not emptied while one reads")
        reading.letGo()
        #expect(await first == .owed)
        try await read
        try await revised
        #expect(try await Self.mark(database) == .cleared)
        #expect(await fixture.store.compaction == .owed)
        #expect(await eventually { clock.waiting == [Self.interval] })
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(rebuilds.runs == 2)
        #expect(try await Self.mark(database) == nil)
    }

    /// The tables are clear and only this clears the files, so whoever asked may go.
    @Test(arguments: [false, true])
    func `one that an erase or a scrub began runs though its caller is cancelled`(isErase: Bool) async throws {
        let hold = Hold()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: hold.rebuild)
        let attribution = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await fixture.write(MadeFlow.exact(1, attribution).opened(fixture.exact))
        let store = fixture.store
        let caller = Task {
            isErase
                ? try await store.eraseActivity(at: Made.time(500))
                : try await store.scrubFarEnds(of: [Self.browser]).compaction
        }
        #expect(await eventually { hold.isInside })
        caller.cancel()
        hold.letGo()
        #expect(try await caller.value == .done)
        #expect(await store.compaction == .notOwed)
    }

    // MARK: - A start

    /// Months of history can take minutes to rebuild, and whoever opens Sight waits for none of them.
    @Test func `a start does not wait for one owed by age: it runs ten minutes after the first write`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let folder = try TemporaryFolder()
        try await fixture.flows.pool.write { try SightDatabase.oweCompaction($0, for: .aged) }
        let url = fixture.flows.database.url
        let copy = try CrashTests.copy(url, walLength: CrashTests.walSize(url), to: folder, name: "Crashed.sqlite")

        let rebuilds = Rebuilds()
        let clock = HandClock()
        let database = try await SightDatabase.open(at: copy, rebuild: rebuilds.run)
        defer { database.close() }
        #expect(database.compactionAtStart == .owed)
        let store = FlowStore(database: database, clock: clock, rebuild: rebuilds.run)
        #expect(await store.compaction == .owed)
        #expect(rebuilds.runs == 0)
        #expect(clock.waiting.isEmpty)
        try await store.scrubFarEnds(of: Made.unrelated)
        #expect(await eventually { clock.waiting == [Self.interval] })
        #expect(rebuilds.runs == 0)
        clock.advance(by: Self.interval)
        #expect(await eventually { await store.compaction == .notOwed })
        #expect(rebuilds.runs == 1)
        #expect(try await Self.mark(database) == nil)
    }

    /// A later version may owe one for a reason of its own. The safe reading is that a person asked.
    @Test func `a mark this version does not know is taken as one for what was cleared`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let folder = try TemporaryFolder()
        try await fixture.flows.pool.write { try $0.execute(sql: "PRAGMA user_version = 7") }
        let url = fixture.flows.database.url
        let copy = try CrashTests.copy(url, walLength: CrashTests.walSize(url), to: folder, name: "Crashed.sqlite")
        let database = try await SightDatabase.open(at: copy)
        defer { database.close() }
        #expect(database.compactionAtStart == .done)
        #expect(try await Self.mark(database) == nil)
    }

    @Test func `what went by its age never lessens what is owed for what was cleared`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let database = fixture.flows.database
        for reason in [CompactionReason.aged, .cleared, .aged] {
            try await database.pool.write { try SightDatabase.oweCompaction($0, for: reason) }
            database.debt.withLock { $0.owe(reason) }
            let marked = try await Self.mark(database)
            #expect(marked == database.debt.withLock(\.reason))
        }
        #expect(try await Self.mark(database) == .cleared)
    }

    // MARK: - A quit

    @Test(arguments: [false, true])
    func `no quit waits for one owed by age, which stays owed`(rebuilding: Bool) async throws {
        let clock = HandClock()
        let rebuilds = Rebuilds()
        let fixture = try await Self.owedByAge(clock, rebuild: rebuilds.run)
        await fixture.store.prepareToQuit(rebuilding: rebuilding)
        #expect(await eventually { clock.waiting.isEmpty })
        try await fixture.open([MadeFlow.seen(1, at: 5)])
        #expect(await fixture.store.compactIfOwed() == .owed)
        #expect(clock.waiting.isEmpty, "a last write starts none either")
        #expect(rebuilds.runs == 0)
        #expect(try await Self.mark(fixture.flows.database) == .aged)
    }

    @Test(arguments: [false, true])
    func `every quit gives up one owed by age that is under way, and the last writes go on`(
        rebuilding: Bool
    ) async throws {
        let clock = HandClock()
        let hold = Hold()
        let fixture = try await Self.owedByAge(clock, rebuild: hold.rebuild)
        clock.advance(by: Self.interval)
        #expect(await eventually { hold.isInside })
        async let written: Void = fixture.open([MadeFlow.seen(1, at: 5)])
        await fixture.store.prepareToQuit(rebuilding: rebuilding)
        try await written
        #expect(hold.begun == 1)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 1)
        #expect(await fixture.store.compactIfOwed() == .owed)
        #expect(try await Self.mark(fixture.flows.database) == .aged)
        #expect(clock.waiting.isEmpty)
    }

    /// Cleared rows are gone from the tables, and the mark has the next start clear the files.
    @Test func `a quit gives up one that something cleared asked for, and the next start runs it`() async throws {
        let hold = Hold()
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: hold.rebuild)
        try await Self.reviseToBrowser(1, in: fixture)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: Self.interval)
        #expect(await eventually { hold.isInside })
        async let written: Void = fixture.open([MadeFlow.seen(2, at: 5)])
        await fixture.store.prepareToQuit(rebuilding: false)
        try await written
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 2)
        #expect(await fixture.store.compactIfOwed() == .owed)
        #expect(hold.begun == 1, "and none is begun for the asking")
        #expect(clock.waiting.isEmpty)
        #expect(try await Self.mark(fixture.flows.database) == .cleared)

        let url = fixture.flows.database.url
        fixture.flows.database.close()
        let database = try await SightDatabase.open(at: url)
        defer { database.close() }
        #expect(database.compactionAtStart == .done)
    }

    /// Whoever asked for the erase or the scrub is answered, and what it cleared is gone from the tables.
    @Test(arguments: [false, true])
    func `a quit gives up the one that an erase or a scrub waits for`(isErase: Bool) async throws {
        let hold = Hold()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: hold.rebuild)
        let attribution = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await fixture.write(MadeFlow.exact(1, attribution).opened(fixture.exact))
        let store = fixture.store
        async let outcome = isErase
            ? store.eraseActivity(at: Made.time(500))
            : store.scrubFarEnds(of: [Self.browser]).compaction
        #expect(await eventually { hold.isInside })
        await store.prepareToQuit(rebuilding: false)
        #expect(try await outcome == .owed)
        #expect(try await Self.mark(fixture.flows.database) == .cleared)
    }

    @Test func `a quit that asks for it waits for one that something cleared asked for`() async throws {
        let hold = Hold()
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: hold.rebuild)
        try await Self.reviseToBrowser(1, in: fixture)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: Self.interval)
        #expect(await eventually { hold.isInside })
        await fixture.store.prepareToQuit(rebuilding: true)
        async let outcome = fixture.store.compactIfOwed()
        hold.letGo()
        #expect(await [.done, .notOwed].contains(outcome), "the one under way pays it, or the one the quit asks for")
        #expect(hold.begun == 1, "neither does the other's work again")
        #expect(try await Self.mark(fixture.flows.database) == nil)
    }
}
