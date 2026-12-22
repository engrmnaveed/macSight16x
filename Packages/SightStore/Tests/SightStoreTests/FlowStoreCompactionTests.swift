// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Synchronization
import Testing

/// When the database's files are rebuilt, and what is said when they could not be (store.md §15.8).
struct FlowStoreCompactionTests {
    /// Rebuilds the files as the store does and counts it, or fails as it is told to.
    private final class Rebuilds: Sendable {
        private let state = Mutex<(runs: Int, failure: ResultCode?)>((0, nil))

        var runs: Int {
            state.withLock(\.runs)
        }

        func fail(_ code: ResultCode?) {
            state.withLock { $0.failure = code }
        }

        func run(_ connection: Database) throws -> Bool {
            let failure = state.withLock { state in
                state.runs += 1
                return state.failure
            }
            if let failure {
                throw DatabaseError(resultCode: failure)
            }
            return try SightDatabase.rebuild(connection)
        }
    }

    private static let browser = Made.appKey("/Applications/Browser.app")
    private static let interval = FlowStore.compactionInterval

    /// Opens a connection of the browser's with its far end, before the store was told what it is.
    private static func openAsBrowser(_ number: UInt8, in fixture: FlowStoreFixture) async throws {
        let attribution = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await fixture.write(MadeFlow.exact(number, attribution).opened(fixture.exact))
    }

    /// Opens a connection as a helper's and revises it to the browser.
    private static func reviseToBrowser(_ number: UInt8, in fixture: FlowStoreFixture) async throws {
        let process = try Made.process(4242)
        let helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        let final = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
        let flow = try MadeFlow.exact(number, helper)
        try await fixture.write(flow.opened(fixture.exact))
        try await fixture.write(flow.revised(final, keepsFarEnd: false))
    }

    @Test func `the interval is ten minutes`() {
        #expect(FlowStore.compactionInterval == .seconds(600))
    }

    @Test func `however many revisions ask, one compaction runs, ten minutes after the first`() async throws {
        let clock = HandClock()
        let rebuilds = Rebuilds()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run)
        #expect(await fixture.store.compaction == .notOwed)
        try await Self.reviseToBrowser(1, in: fixture)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: .seconds(300))
        try await Self.reviseToBrowser(2, in: fixture)
        clock.advance(by: .seconds(299))
        try await Self.reviseToBrowser(3, in: fixture)
        #expect(clock.waiting == [.seconds(1)], "the first one's time stands")
        #expect(await fixture.store.compaction == .owed)
        #expect(rebuilds.runs == 0)
        clock.advance(by: .seconds(1))
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        #expect(rebuilds.runs == 1)
        #expect(clock.waiting.isEmpty, "nothing is owed, so nothing waits")

        try await Self.reviseToBrowser(4, in: fixture)
        #expect(await eventually { clock.waiting == [Self.interval] }, "no two come closer together")
        clock.advance(by: Self.interval)
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        #expect(rebuilds.runs == 2)
    }

    @Test func `an orderly quit runs one that is owed, once, and none that is not`() async throws {
        let clock = HandClock()
        let rebuilds = Rebuilds()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run)
        #expect(await fixture.store.compactIfOwed() == .notOwed)
        #expect(rebuilds.runs == 0)
        try await Self.reviseToBrowser(1, in: fixture)
        #expect(await eventually { !clock.waiting.isEmpty })
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(await fixture.store.compactIfOwed() == .notOwed)
        #expect(rebuilds.runs == 1)
        #expect(await eventually { clock.waiting.isEmpty }, "it no longer waits for one")
    }

    @Test func `one that could not run is said, stays owed, and is tried again after the interval`() async throws {
        let failures: [(ResultCode, FlowCompactionFailure)] = [
            (.SQLITE_FULL, .noRoom), (.SQLITE_BUSY, .busy), (.SQLITE_IOERR, .other),
        ]
        for (code, failure) in failures {
            let clock = HandClock()
            let rebuilds = Rebuilds()
            let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run)
            rebuilds.fail(code)
            try await Self.reviseToBrowser(1, in: fixture)
            for attempt in 1 ... 2 {
                #expect(await eventually { clock.waiting == [Self.interval] })
                clock.advance(by: Self.interval)
                #expect(await eventually { rebuilds.runs == attempt })
                #expect(await eventually { await fixture.store.compaction == .failed(failure) })
            }
            #expect(await fixture.store.compactIfOwed() == .failed(failure), "at a quit too")
            rebuilds.fail(nil)
            #expect(await eventually { clock.waiting == [Self.interval] })
            clock.advance(by: Self.interval)
            #expect(await eventually { await fixture.store.compaction == .notOwed })
            #expect(rebuilds.runs == 4)
        }
    }

    @Test func `a scrub says what came of its compaction, and its tables are clear either way`() async throws {
        let clock = HandClock()
        let rebuilds = Rebuilds()
        let fixture = try await FlowStoreFixture.make(clock: clock, rebuild: rebuilds.run)
        try await Self.openAsBrowser(1, in: fixture)
        rebuilds.fail(.SQLITE_FULL)
        let first = try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(first == FlowScrubResult(connections: 1, compaction: .failed(.noRoom)))
        #expect(try await fixture.rows("SELECT host, destination FROM flow") == [["NULL", "1"]])
        let second = try await fixture.store.scrubFarEnds(of: [Self.browser])
        #expect(second == FlowScrubResult(connections: 0, compaction: .failed(.noRoom)), "it is still owed")
        #expect(rebuilds.runs == 1, "a scrub with nothing to clear asks for none")

        rebuilds.fail(nil)
        #expect(await eventually { clock.waiting == [Self.interval] })
        clock.advance(by: Self.interval)
        #expect(await eventually { await fixture.store.compaction == .notOwed })
        #expect(rebuilds.runs == 2)
    }

    @Test func `a scrub rebuilds the files only when it cleared something, a contact alone included`() async throws {
        let rebuilds = Rebuilds()
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: rebuilds.run)
        try await Self.openAsBrowser(1, in: fixture)
        #expect(try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Unmet.app")])
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(rebuilds.runs == 0)
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow") }
        #expect(try await fixture.store.scrubFarEnds(of: [Self.browser])
            == FlowScrubResult(connections: 0, compaction: .done))
        #expect(try await fixture.store.scrubFarEnds(of: [Self.browser])
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(rebuilds.runs == 1)
    }

    /// The copy goes to a file and few changed pages are held, for as long as the files are rebuilt and no longer.
    @Test func `a compaction leaves the connection with the settings it had`() async throws {
        func settings(_ fixture: FlowStoreFixture) async throws -> [Int?] {
            try await fixture.flows.pool.write { connection in
                try ["temp_store", "cache_spill"].map { try Int.fetchOne(connection, sql: "PRAGMA \($0)") }
            }
        }
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        let before = try await settings(fixture)
        #expect(before.first == 2)
        try await Self.reviseToBrowser(1, in: fixture)
        #expect(await fixture.store.compactIfOwed() == .done)
        #expect(try await settings(fixture) == before)
        await #expect(throws: DatabaseError.self, "it cannot run inside a transaction") {
            _ = try await fixture.flows.pool.write(SightDatabase.rebuild)
        }
        #expect(try await settings(fixture) == before)
    }

    @Test func `a store that was closed says so, and waits for nothing`() async throws {
        let clock = HandClock()
        let fixture = try await FlowStoreFixture.make(clock: clock)
        try await Self.reviseToBrowser(1, in: fixture)
        fixture.flows.database.close()
        #expect(await fixture.store.compactIfOwed() == .failed(.notOpen))
        #expect(await fixture.store.compaction == .failed(.notOpen))
        #expect(await eventually { clock.waiting.isEmpty })
    }
}
