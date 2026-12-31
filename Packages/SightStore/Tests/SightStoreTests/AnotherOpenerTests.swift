// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// Another that has the file open can clear something at any moment, and die before it has rebuilt the file (store.md
/// §18). Its mark is the same as the store's own, so whatever the store does just then may not take it back. Each test
/// holds what the store says against the names that are left in the files.
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct AnotherOpenerTests {
    /// Connections enough that an erase leaves names in every part of the file.
    private static let connections = 1000

    /// A store with connections, and another that has its file open.
    private static func made() async throws -> (OwedWorld, AnotherOpener) {
        let world = try await OwedWorld()
        try await world.connect(connections)
        return (world, AnotherOpener(url: world.database.url))
    }

    /// Something is left, the question says so, and the call then leaves nothing.
    private static func expectLeftAndThenDone(_ world: OwedWorld) async throws {
        #expect(try world.copiesOfTheHosts() > 0)
        #expect(await world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(try world.copiesOfTheHosts() == 0)
        #expect(await !world.store.isClearingOwed())
        #expect(try await world.mark() == nil)
    }

    /// A read that goes on. A compaction can rebuild the file meanwhile, and empties the log only when it is over.
    private static func read(_ database: SightDatabase) async -> (hold: Hold, task: Task<Void, any Error>) {
        let hold = Hold()
        let task = Task { try await hold.read(database) }
        #expect(await eventually { hold.isInside })
        return (hold, task)
    }

    private static func isRebuilt(_ world: OwedWorld) async -> Bool {
        await eventually { world.database.debt.withLock(\.isRebuilt) }
    }

    // MARK: - The rebuild's mark

    /// "Done" is right of what was owed when it was called. What the other cleared since is not passed over.
    @Test func `what it clears while the call waits for a read stays owed`() async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        let page = await Self.read(world.database)
        async let isFinished = world.store.finishClearing()
        #expect(await Self.isRebuilt(world))
        try other.erase()
        page.hold.letGo()
        #expect(await isFinished)
        try await page.task.value
        try await Self.expectLeftAndThenDone(world)
    }

    /// Nothing was cleared in this store, so only the file says that something was. The store then has it done as soon
    /// as after a clearing of its own.
    @Test func `what it clears while a rebuild for age alone waits is owed as something cleared`() async throws {
        let (world, other) = try await Self.made()
        try await world.database.pool.write { [database = world.database] connection in
            try SightDatabase.oweCompaction(connection, for: .aged)
            database.debt.withLock { $0.owe(.aged) }
        }
        let page = await Self.read(world.database)
        async let outcome = world.store.compact()
        #expect(await Self.isRebuilt(world))
        try other.erase()
        page.hold.letGo()
        #expect(await outcome == .owed)
        try await page.task.value
        let reason = world.database.debt.withLock { $0.reason }
        #expect(reason == .cleared)
        try await Self.expectLeftAndThenDone(world)
    }

    /// The store's own rebuild is through and only its log is left to empty, and that is all a later try would do.
    @Test(arguments: [false, true])
    func `what it clears after a rebuild whose log could not be emptied is seen`(isTriedAgain: Bool) async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        let reader = try await SightDatabase.open(at: world.database.url)
        defer { reader.close() }
        let page = await Self.read(reader)
        #expect(await world.store.compactIfOwed() == .failed(.busy))
        page.hold.letGo()
        try await page.task.value
        #expect(await Self.isRebuilt(world))
        try other.erase()
        if isTriedAgain {
            #expect(await world.store.compactIfOwed() == .done)
            #expect(try world.copiesOfTheHosts() == 0)
            #expect(await !world.store.isClearingOwed())
        } else {
            try await Self.expectLeftAndThenDone(world)
        }
        #expect(world.rebuilds.runs == 2)
    }

    /// The store looks at the mark when it is called: what was cleared before that is part of its answer, also where
    /// its own rebuild was through already and only its mark could not be taken back.
    @Test func `what it cleared before the call is part of the answer`() async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        let version = try await world.database.pool.writeWithoutTransaction(SightDatabase.othersVersion)
        world.database.debt.withLock { debt in
            debt.wasRebuilt(at: version)
            debt.logWasEmptied()
        }
        try other.erase()
        world.rebuilds.fail(.SQLITE_IOERR)
        #expect(await !world.store.finishClearing())
        world.rebuilds.fail(nil)
        try await Self.expectLeftAndThenDone(world)
    }

    /// The rebuild has ended, and nobody has said so yet.
    @Test func `what it clears right after a rebuild stays owed`() async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        let store = FlowStore(database: world.database, clock: HandClock(), rebuild: { connection in
            try SightDatabase.rebuild(connection)
            try other.erase()
        })
        try await store.scrubFarEnds(of: Made.unrelated)
        #expect(await store.compactIfOwed() == .owed)
        try await Self.expectLeftAndThenDone(world)
    }

    /// Whether anybody else has written is looked at, and the mark taken back, in one transaction.
    @Test func `it cannot write between the look and the taking back of the mark`() async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        let refusal = Mutex<ResultCode?>(nil)
        try await world.database.pool.whenWriterBegins(StoreSQL.compactionDone) {
            do {
                try other.write(waits: false, AnotherOpener.erase)
            } catch {
                refusal.withLock { $0 = (error as? DatabaseError)?.resultCode }
            }
        }
        #expect(await world.store.finishClearing())
        let code = refusal.withLock { $0 }
        #expect(code == .SQLITE_BUSY)
        #expect(try await world.mark() == nil)
    }

    @Test func `what it clears during the rebuild at a start stays owed`() async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        #expect(world.database.close())
        let database = try await SightDatabase.open(at: world.database.url, rebuild: { connection in
            try SightDatabase.rebuild(connection)
            try other.erase()
        })
        defer { database.close() }
        #expect(database.compactionAtStart == .failed(.busy))
        #expect(try world.copiesOfTheHosts() > 0)
        let store = FlowStore(database: database, clock: HandClock())
        #expect(await store.compaction == .failed(.busy), "it is tried again as one for something cleared")
        try await store.scrubFarEnds(of: Made.unrelated)
        #expect(await store.isClearingOwed())
        #expect(await store.finishClearing())
        #expect(try world.copiesOfTheHosts() == 0)
        #expect(await !store.isClearingOwed())
    }

    /// Nobody can tell what another wrote. So the store does its work once more, and then it is done.
    @Test func `where it only wrote something the files are rebuilt once too often`() async throws {
        let (world, other) = try await Self.made()
        try await world.owe(.revision)
        let page = await Self.read(world.database)
        async let outcome = world.store.compactIfOwed()
        #expect(await Self.isRebuilt(world))
        try other.writeSomethingElse()
        page.hold.letGo()
        #expect(await outcome == .owed)
        try await page.task.value
        #expect(await world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(await !world.store.isClearingOwed())
        #expect(world.rebuilds.runs == 2)
    }

    /// It has the writer, and nobody sees yet what it deletes.
    @Test func `while it writes nothing is said to be done`() async throws {
        let (world, other) = try await Self.made()
        // It fails at once and not after ten seconds.
        try await world.database.pool.writeWithoutTransaction { try $0.execute(sql: "PRAGMA busy_timeout = 0") }
        let hold = Hold()
        let writing = Task.detached {
            try other.write { connection in
                try AnotherOpener.erase(connection)
                try hold.wait(connection)
            }
        }
        #expect(await eventually { hold.isInside })
        #expect(await world.store.isClearingOwed())
        #expect(await !world.store.finishClearing())
        #expect(hold.isInside, "or it was over by then")
        hold.letGo()
        try await writing.value
        try await Self.expectLeftAndThenDone(world)
    }

    // MARK: - The answers' mark

    /// Its answers go between the emptying of the log and the taking back of the mark.
    @Test func `an answer that it takes back during a clean-up stays owed`() async throws {
        let world = try await OwedWorld()
        let other = AnotherOpener(url: world.database.url)
        let isEmptied: ProgramAnswerStore.EmptyLog = { _ in false }
        let answers = try #require(ProgramAnswerStore(
            database: world.database,
            build: "1",
            clock: ManualStoreClock(wall: Made.time(0)),
            emptyLog: isEmptied
        ))
        try await answers.keep(.agent, for: AnswerFixture.program(7))
        try await answers.keep(.agent, for: AnswerFixture.program(8))
        try await answers.takeBack(AnswerFixture.program(8))
        let outcome = await ProgramAnswerStore.payDebt(of: world.database.pool, by: { connection in
            let isEmptied = try SightDatabase.truncateWAL(connection)
            try other.eraseAnswers()
            return isEmptied
        })
        #expect(outcome == .failed(.busy))
        #expect(try await answers.answers().isEmpty)
        #expect(try world.copiesOfTheAnswer() > 0)
        #expect(try await world.owesAnAnswer())
        #expect(await world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(try world.copiesOfTheAnswer() == 0)
        #expect(await !world.store.isClearingOwed())
    }

    // MARK: - What it goes by

    /// SQLite's own number tells of every other connection's changes and of none of the writer's.
    @Test func `only what another changes is another version`() async throws {
        let (world, other) = try await Self.made()
        let pool = world.database.pool
        func version() async throws -> Int {
            let version = try await pool.writeWithoutTransaction { try SightDatabase.othersVersion($0) }
            return try #require(version)
        }
        let first = try await version()
        try await world.owe(.revision)
        #expect(try await version() == first, "a write")
        try await pool.writeWithoutTransaction(SightDatabase.rebuild)
        #expect(try await version() == first, "a rebuild")
        #expect(try await pool.alone(SightDatabase.truncateWAL))
        #expect(try await version() == first, "the log emptied")
        _ = try await world.fixture.contents()
        #expect(try await version() == first, "a read")
        try other.writeSomethingElse()
        #expect(try await version() != first)
    }
}
