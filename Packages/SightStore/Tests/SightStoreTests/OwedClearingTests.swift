// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// What is still owed for what was deleted, asked and done as one (store.md §18).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct OwedClearingTests {
    /// Keeps the writer until it is let go.
    private static func hold(_ hold: Hold, _ database: SightDatabase) async -> Task<Void, any Error> {
        let holding = Task { try await database.pool.writeWithoutTransaction { try hold.wait($0) } }
        #expect(await eventually { hold.isInside })
        return holding
    }

    // MARK: - Each of them

    @Test func `where nothing was deleted nothing is owed, and nothing is done`() async throws {
        let world = try await OwedWorld()
        try await world.fixture.open([MadeFlow.seen(1, at: 5)])
        #expect(await !world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(world.rebuilds.runs == 0 && world.disk.asked == 0)
    }

    @Test(arguments: OwedDebt.allCases)
    func `each is counted, and none is left`(debt: OwedDebt) async throws {
        let world = try await OwedWorld()
        try await world.owe(debt)
        #expect(await world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(await !world.store.isClearingOwed())
        #expect(world.store.clearing == nil)
        #expect(try await world.mark() == nil)
        #expect(try await !world.owesAnAnswer())
        #expect(try world.copiesOfTheAnswer() == 0)
    }

    /// Names stay in the unused part of pages when rows are deleted. Only the rebuild clears those.
    @Test(arguments: [OwedDebt.erase, .anotherOpener, .list, .dailySearch, .notLookedFor])
    func `no copy of a name stays in the files`(debt: OwedDebt) async throws {
        let world = try await OwedWorld()
        try await world.owe(debt, connections: 1000)
        #expect(try world.copiesOfTheHosts() > 0)
        #expect(await world.store.finishClearing())
        #expect(try world.copiesOfTheHosts() == 0)
    }

    @Test func `all of them together are done in one go`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.answer)
        try await world.owe(.list)
        #expect(await world.store.finishClearing())
        #expect(await !world.store.isClearingOwed())
        #expect(world.rebuilds.runs == 1, "the clearing by the list owed it")
        #expect(try await world.fixture.records().map(\.facts.remote) == [.unknown(.notKept)])
    }

    @Test func `one that cannot be done does not keep the others from it`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.answer)
        try await world.owe(.revision)
        world.rebuilds.fail(.SQLITE_IOERR)
        #expect(await !world.store.finishClearing())
        #expect(try await !world.owesAnAnswer())
        #expect(await world.store.isClearingOwed())
        world.rebuilds.fail(nil)
        #expect(await world.store.finishClearing())
    }

    /// The rebuild comes after the clearing that owes it, and its own result counts.
    @Test(arguments: [OwedDebt.list, .notLookedFor])
    func `what is cleared and stays in the files is not done`(debt: OwedDebt) async throws {
        let world = try await OwedWorld()
        try await world.owe(debt)
        world.rebuilds.fail(.SQLITE_IOERR)
        #expect(await !world.store.finishClearing())
        #expect(world.store.clearing == nil, "a read need not wait for the files")
        #expect(await world.store.isClearingOwed())
        world.rebuilds.fail(nil)
        #expect(await world.store.finishClearing())
        #expect(await !world.store.isClearingOwed())
    }

    /// A person deleted nothing, and a rebuild of a long history takes a minute.
    @Test func `what went by its age is not counted, and not done`() async throws {
        let world = try await OwedWorld()
        try await world.fixture.runDay(at: 35 * FlowStoreFixture.day)
        #expect(await world.store.compaction == .owed)
        #expect(await !world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(world.rebuilds.runs == 0)
        #expect(try await world.mark() == .aged)
    }

    // MARK: - What the store cannot know

    /// What the last run left to clear by its list has no mark, and every start clears by the whole list again.
    @Test func `before the browsers are named it says that something may be owed`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database, clock: HandClock())
        #expect(await store.isClearingOwed())
        #expect(await !store.finishClearing())
        try await store.scrubFarEnds(of: Made.unrelated)
        #expect(await !store.isClearingOwed())
        #expect(await store.finishClearing())
    }

    @Test func `once the database is closed it knows nothing`() async throws {
        let world = try await OwedWorld()
        #expect(world.database.close())
        #expect(await world.store.isClearingOwed())
        #expect(await !world.store.finishClearing())
    }

    @Test func `a mark that cannot be read counts as owed`() async throws {
        let world = try await OwedWorld()
        try await world.database.pool.write { try $0.execute(sql: "DROP TABLE program_answer_debt") }
        #expect(await world.store.isClearingOwed())
        #expect(await !world.store.finishClearing())
    }

    // MARK: - What goes on meanwhile

    /// An erase that has the writer has deleted nothing yet for anybody who reads.
    @Test func `an erase under way is waited for`() async throws {
        let world = try await OwedWorld()
        let hold = Hold()
        let erasing = Task { [database = world.database] in
            try await database.pool.write { connection in
                try hold.wait(connection)
                try SightDatabase.oweCompaction(connection, for: .cleared)
                database.debt.withLock { $0.owe(.cleared) }
            }
        }
        #expect(await eventually { hold.isInside })
        let asking = Task { await world.store.isClearingOwed() }
        // Time for an answer that does not wait. One that does is right however long this takes.
        try await Task.sleep(for: .milliseconds(50))
        hold.letGo()
        #expect(await asking.value)
        try await erasing.value
    }

    /// It holds the writer, and nothing says beforehand what waits behind it.
    @Test func `a rebuild for age alone is waited for, though it is not counted`() async throws {
        let hold = Hold()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: hold.rebuild)
        try await fixture.runDay(at: 35 * FlowStoreFixture.day)
        let rebuilding = Task { await fixture.store.compact() }
        #expect(await eventually { hold.isInside })
        let isAnswered = Mutex(false)
        let asking = Task {
            defer { isAnswered.withLock { $0 = true } }
            return await fixture.store.isClearingOwed()
        }
        // Time for an answer that does not wait.
        try await Task.sleep(for: .milliseconds(50))
        let isEarly = isAnswered.withLock { $0 }
        #expect(!isEarly)
        hold.letGo()
        #expect(await !asking.value)
        #expect(await rebuilding.value == .done)
    }

    /// The files are without what was deleted before. What a last connection leaves is the stop's to clear.
    @Test func `what comes to be owed meanwhile does not make it fail`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.revision)
        let database = world.database
        let reading = Hold()
        async let read: Void = reading.read(database)
        #expect(await eventually { reading.isInside })
        async let isFinished = world.store.finishClearing()
        #expect(await eventually { world.rebuilds.runs == 1 })
        async let revised: Void = OwedWorld.reviseToBrowser(2, in: world.fixture)
        #expect(await eventually { database.debt.withLock(\.asked) == 2 }, "the log is not emptied while one reads")
        reading.letGo()
        #expect(await isFinished)
        try await read
        try await revised
        #expect(await world.store.isClearingOwed())
    }

    /// The pipeline tries again by itself, and the two are part of one closing.
    @Test func `beside a clearing by the list that is under way it leaves the reads open`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.list)
        let hold = Hold()
        let holding = await Self.hold(hold, world.database)
        let pipelines = Task { try await world.store.scrubFarEnds(of: [OwedWorld.browser]) }
        #expect(await eventually { world.store.clearing == .underWay })
        let finishing = Task { await world.store.finishClearing() }
        hold.letGo()
        #expect(await finishing.value)
        #expect(world.store.clearing == nil)
        _ = try await pipelines.value
        try await holding.value
        #expect(await !world.store.isClearingOwed())
    }

    /// The pipeline would not try once more, since its own was through.
    @Test func `where it fails beside one that succeeds, the reads are open all the same`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.list)
        let pipelines = world.store.database.farEnds.withLock { $0.close(for: .list) }
        world.disk.free(0)
        #expect(await !world.store.finishClearing())
        #expect(world.store.clearing != nil)
        world.store.database.farEnds.withLock { $0.cleared(pipelines) }
        #expect(world.store.clearing == nil)
    }

    // MARK: - A cancel

    @Test func `a question whose task is cancelled waits no longer`() async throws {
        let world = try await OwedWorld()
        let hold = Hold()
        let holding = await Self.hold(hold, world.database)
        let asking = Task { await world.store.isClearingOwed() }
        asking.cancel()
        #expect(await asking.value)
        #expect(hold.isInside, "or it waited for the writer")
        hold.letGo()
        try await holding.value
    }

    /// The tables are clear and only the rebuild clears the files, so it goes on.
    @Test func `a cancel ends the wait, and what was begun goes on`() async throws {
        let hold = Hold()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: hold.rebuild)
        try await OwedWorld.reviseToBrowser(1, in: fixture)
        let finishing = Task { await fixture.store.finishClearing() }
        #expect(await eventually { hold.isInside })
        finishing.cancel()
        #expect(await !finishing.value)
        #expect(hold.isInside, "or it waited for the rebuild")
        #expect(await fixture.store.isClearingOwed())
        hold.letGo()
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        #expect(hold.begun == 1)
        #expect(await !fixture.store.isClearingOwed())
    }

    /// It is cut off by nothing but the end of the app, and is whole or not there.
    @Test(arguments: [OwedDebt.list, .dailySearch, .notLookedFor])
    func `a clearing goes on when whoever asked for it is cancelled`(debt: OwedDebt) async throws {
        let world = try await OwedWorld()
        try await world.owe(debt)
        let hold = Hold()
        let holding = await Self.hold(hold, world.database)
        let finishing = Task { await world.store.finishClearing() }
        // Where nobody had looked yet, it closes the reads once it has found something.
        #expect(await eventually { world.store.clearing == .underWay })
        finishing.cancel()
        #expect(await !finishing.value)
        #expect(hold.isInside, "or it waited for the writer")
        hold.letGo()
        try await holding.value
        #expect(await eventually { world.store.clearing != .underWay })
        try #require(world.store.clearing == nil, "or it was cut off")
        #expect(await eventually { await !world.store.isClearingOwed() })
        #expect(try world.copiesOfTheHosts() == 0)
    }

    // MARK: - The stop

    /// For a record that is deleted: nobody waits for a rebuild of files that go.
    @Test func `a store that is told of the quit closes without its rebuild`() async throws {
        let hold = Hold()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: hold.rebuild)
        try await OwedWorld.reviseToBrowser(1, in: fixture)
        let finishing = Task { await fixture.store.finishClearing() }
        #expect(await eventually { hold.isInside })
        await fixture.store.prepareToQuit(rebuilding: false)
        #expect(fixture.flows.database.close())
        #expect(await !finishing.value)
        #expect(hold.begun == 1)
        let again = try await SightDatabase.open(at: fixture.flows.database.url)
        defer { again.close() }
        #expect(again.compactionAtStart == .done, "it was given up, and still owed")
    }

    /// For a record that is kept: the last writes may owe something, and an answer is no part of the pipeline's stop.
    @Test func `after a quit that asks for the rebuild all of it can still be done`() async throws {
        let world = try await OwedWorld()
        await world.store.prepareToQuit(rebuilding: true)
        try await world.owe(.revision)
        try await world.owe(.answer)
        #expect(await world.store.compactIfOwed() == .done)
        #expect(await world.store.isClearingOwed(), "the answer's")
        #expect(await world.store.finishClearing())
        #expect(await !world.store.isClearingOwed())
        #expect(world.rebuilds.runs == 1)
    }

    @Test func `after a quit that asks for none it begins none`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.revision)
        await world.store.prepareToQuit(rebuilding: false)
        #expect(await !world.store.finishClearing())
        #expect(world.rebuilds.runs == 0)
        #expect(await world.store.isClearingOwed())
    }
}
