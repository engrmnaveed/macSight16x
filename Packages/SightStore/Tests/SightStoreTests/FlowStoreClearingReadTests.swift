// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// No read gives where a listed browser connected while that is still to be cleared (store.md §15.8).
@Suite(.timeLimit(.minutes(25)))
struct FlowStoreClearingReadTests {
    private static let browser = Made.appKey("/Applications/Browser.app")

    /// A store that holds one connection of an app that nobody has said yet is a browser. Every read gives where it
    /// went.
    private static func stored() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        let app = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await fixture.write(MadeFlow(1, app).opened(fixture.looks))
        #expect(await FarEndRead.places(in: fixture.store).count == FarEndRead.allCases.count)
        return fixture
    }

    // MARK: - The three windows

    /// The bad case is a start after an update whose list is longer.
    @Test func `after a start none is read until the browsers are named and cleared`() async throws {
        let fixture = try await Self.stored()
        let reopened = FlowStore(database: fixture.flows.database)
        #expect(await FarEndRead.places(in: reopened).isEmpty)
        try await reopened.scrubFarEnds(of: [Self.browser])
        #expect(await FarEndRead.places(in: reopened).isEmpty)
    }

    /// A read sees the database as it was before a transaction that is under way.
    @Test func `none is read while a scrub is under way`() async throws {
        let fixture = try await Self.stored()
        let scrub = HeldWork()
        try await fixture.beforeEachChange(scrub.hold)
        async let result = fixture.store.scrubFarEnds(of: [Self.browser])
        await scrub.arrival()
        let places = await FarEndRead.places(in: fixture.store)
        scrub.letGo()
        #expect(places.isEmpty)
        #expect(try await result.connections == 1)
    }

    /// It has read them already, and gives them back when they are cleared.
    @Test func `a read that began before the browser was named does not give them either`() async throws {
        let fixture = try await Self.stored()
        let (read, scrub) = (HeldWork(), HeldWork())
        try await fixture.beforeEachChange(scrub.arrive)
        let page = Task {
            try await fixture.store.readFarEnds { reader in
                let page = try reader.changes(after: 0, limit: 10)
                read.hold()
                return page
            }
        }
        await read.arrival()
        async let result = fixture.store.scrubFarEnds(of: [Self.browser])
        await scrub.arrival()
        read.letGo()
        #expect(try await result.connections == 1)
        let given = try? await page.value.records.filter { !$0.facts.isFarEndNotKept }
        #expect(given?.isEmpty != false)
    }

    @Test func `after a scrub that failed none is read until one succeeds`() async throws {
        let fixture = try await Self.stored()
        try await fixture.failChanges(true)
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: [Self.browser]) }
        #expect(await FarEndRead.places(in: fixture.store).isEmpty)
        try await fixture.failChanges(false)
        #expect(try await fixture.store.scrubFarEnds(of: [Self.browser]).connections == 1)
        #expect(await FarEndRead.places(in: fixture.store).isEmpty)
    }

    /// The day's work learns from a signature read since that an older connection was a browser's too.
    @Test func `after a daily clearing that failed none is read until one succeeds`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let unread = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copyUnread.forSystem(5001))
        let read = try MadeFlow.seen(2, at: 9, to: 2, MadeProgram.copy.forSystem(5002))
        try await fixture.write(unread.opened(fixture.looks), read.opened(fixture.looks, farEndNotKept: true))
        try await fixture.failChanges(true)
        await #expect(throws: FlowSinkError.self) { try await fixture.store.runJobs(at: Made.time(60)) }
        #expect(await FarEndRead.places(in: fixture.store).isEmpty)
        try await fixture.failChanges(false)
        try await fixture.runDay(at: 86400)
        #expect(try await fixture.records().allSatisfy(\.facts.isFarEndNotKept))
    }

    /// What could not be cleared has gone by its age since. The next search finds nothing, and nothing is owed.
    @Test func `after a daily clearing that failed one that finds nothing opens the reads again`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copyUnread.forSystem(5001)).ended(at: 6),
        ])
        let read = try MadeFlow.seen(2, at: 9, to: 2, MadeProgram.copy.forSystem(5002))
        try await fixture.write(read.opened(fixture.looks, farEndNotKept: true))
        try await fixture.failChanges(true)
        let month = 40.0 * 86400
        await #expect(throws: FlowSinkError.self) { try await fixture.store.runJobs(at: Made.time(month)) }
        #expect(fixture.store.clearing == .failed(.databaseFailed))
        try await fixture.failChanges(false)
        for minute in 1 ... 20 {
            try await fixture.store.runJobs(at: Made.time(month + Double(minute) * 60))
        }
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination IS NOT 1") == 0)
        #expect(fixture.store.clearing == nil)
    }

    // MARK: - What a failure says and leaves

    /// A clearing by the list has two parts, and the second begins with a search.
    @Test func `a search that fails is said as well`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copy.forSystem(5001))])
        // The search goes by it, and what comes before the search does not.
        try await fixture.flows.pool.write { try $0.execute(sql: "DROP INDEX flow_process") }
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: MadeProgram.browsers) }
        #expect(fixture.store.clearing == .failed(.databaseFailed))
    }

    private static func log(of fixture: FlowStoreFixture) throws -> Data {
        try Data(contentsOf: URL(filePath: fixture.flows.database.url.path(percentEncoded: false) + "-wal"))
    }

    /// What a long one wrote there before it failed is room that the disk may need.
    @Test func `a clearing that fails leaves nothing in the log`() async throws {
        let fixture = try await Self.stored()
        #expect(try !Self.log(of: fixture).isEmpty)
        try await fixture.failChanges(true)
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: [Self.browser]) }
        #expect(try Self.log(of: fixture).isEmpty)
    }

    /// The first part is done then, and what it cleared is not to stay in the log until the next call.
    @Test func `a search that fails leaves nothing in the log of what the first part cleared`() async throws {
        let fixture = try await Self.stored()
        let address = try await fixture.flows.pool.read { connection in
            try #require(try Data.fetchOne(connection, sql: "SELECT remote_address FROM flow"))
        }
        #expect(try Self.log(of: fixture).range(of: address) != nil)
        // The search reads a connection only for a process at a browser's path.
        try await fixture.write(MadeFlow.seen(2, at: 9, to: 2, MadeProgram.copy.forSystem(5002)).opened(fixture.looks))
        try await fixture.flows.pool.write { try $0.execute(sql: "DROP INDEX flow_process") }
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: MadeProgram.browsers) }
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE remote_address IS NULL") == 1)
        #expect(try Self.log(of: fixture).range(of: address) == nil)
    }

    /// An earlier one may have cleared all there was and not have come as far as the log.
    @Test func `one that finds nothing empties the log all the same`() async throws {
        let fixture = try await Self.stored()
        #expect(try !Self.log(of: fixture).isEmpty)
        #expect(try await fixture.store.scrubFarEnds(of: Made.unrelated).connections == 0)
        #expect(try Self.log(of: fixture).isEmpty)
    }

    // MARK: - Any order

    @Test(.serialized, arguments: 1 ... 60)
    func `in any order of naming, failing, starting again and reading none is given that is a browser's`(
        seed: UInt64
    ) async throws {
        var world = try await ClearingWorld(seed: seed)
        try await world.play(steps: 60)
        #expect(world.given > 0 && world.refused > 0, "it saw both")
    }

    // MARK: - What is given meanwhile

    /// They tell of no far end, and a page needs them to say what it can show.
    @Test func `when Sight was looking is read all the same`() async throws {
        let fixture = try await Self.stored()
        let store = FlowStore(database: fixture.flows.database)
        let day = Made.time(0) ..< Made.time(86400)
        #expect(store.clearing == .underWay)
        #expect(try await store.unfinishedRuns().count == 2)
        #expect(try await store.latestRun(of: .sampling) != nil)
        #expect(try await store.observation(over: day).runs.count == 2)
        #expect(try await store.sessions(during: day, limit: 10).sessions.isEmpty)
        #expect(try await store.missingConnections(in: day).isEmpty)
        #expect(try await store.lastErased() == nil)
        #expect(try await store.leftOpen().connections.count == 1)
    }

    // MARK: - The day's work

    /// What is past its time goes all the same: it is the last thing that bounds how long a far end stays.
    @Test func `a clearing that fails holds back nothing else of the day`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let month = 40.0 * 86400
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copyUnread.forSystem(5001)).ended(at: 6),
            MadeFlow.seen(2, at: month, to: 2, MadeProgram.copyUnread.forSystem(5002)),
            MadeFlow.seen(3, at: month, to: 3, MadeProgram.copy.forSystem(5003)),
        ])
        try await fixture.failChanges(true)
        for minute in 1 ... 20 {
            try? await fixture.store.runJobs(at: Made.time(month + Double(minute) * 60))
        }
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 2, "the one that is past its time is gone")
        #expect(await fixture.store.jobs.lastRetained == FlowRetentionDay.day(of: Made.time(month).stored))
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination = 1") == 0, "none is cleared")
        try await fixture.failChanges(false)
        try await fixture.runDay(at: month + 86400)
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination = 1") == 2)
    }
}
