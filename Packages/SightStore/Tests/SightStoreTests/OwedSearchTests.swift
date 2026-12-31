// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows
@testable import SightStore
import Testing

/// What a browser's program left that nobody has found yet counts as owed too, and is cleared (store.md §18).
/// The limit is a ceiling for a test that hangs, not a time the tests are held to.
@Suite(.timeLimit(.minutes(25)))
struct OwedSearchTests {
    /// The question only reads, and shuts nobody out.
    @Test func `the question finds it, and leaves it and the reads as they are`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.notLookedFor)
        let before = try await world.fixture.contents()
        #expect(await world.store.isClearingOwed())
        #expect(world.store.clearing == nil)
        #expect(try await world.fixture.contents() == before)
    }

    /// Its program is learned to be a browser's only after it had connected.
    @Test func `an agent's session is found as well as a program`() async throws {
        let world = try await OwedWorld()
        try await world.store.scrubFarEnds(of: MadeRoot.browsers)
        try await world.fixture.open([MadeFlow.seen(3, at: 5, to: 3, MadeRoot.honest.tool(5002))])
        #expect(await !world.store.isClearingOwed())
        try await world.database.pool.write {
            try $0.execute(sql: "UPDATE session SET root_signing_id = 'com.example.web-helper'")
        }
        #expect(await world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(try await world.fixture.records().map(\.facts.remote) == [.unknown(.notKept)])
        #expect(await !world.store.isClearingOwed())
    }

    /// The day's search leaves no sign where it fails before it has found anything, as at a stop.
    @Test func `a search of the day that failed is made again`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.notLookedFor)
        let searching = Task {
            while !Task.isCancelled {
                await Task.yield()
            }
            await #expect(throws: FlowSinkError.writeFailed) { try await world.store.clearPrograms() }
        }
        searching.cancel()
        await searching.value
        #expect(world.store.clearing == nil)
        #expect(await world.store.isClearingOwed())
        #expect(await world.store.finishClearing())
        #expect(try world.copiesOfTheHosts() == 0)
    }

    @Test func `where it cannot look something may be owed`() async throws {
        let world = try await OwedWorld()
        try await world.database.pool.write { try $0.execute(sql: "DROP TABLE process") }
        #expect(await world.store.isClearingOwed())
        #expect(await !world.store.finishClearing())
    }

    /// The last connections before a stop: one of them says whose program another was.
    @Test func `it looks after the writes that were waiting`() async throws {
        let world = try await OwedWorld()
        try await world.owe(.notLookedFor)
        #expect(await world.store.finishClearing())
        let late = try MadeFlow.exact(9, MadeProgram.copyUnread.forSystem(5009)).opened(world.fixture.exact)
        let hold = Hold()
        let writing = Task { [database = world.database] in
            try await database.pool.write { connection in
                var writer = try FlowWriter(connection, memory: FlowMemory(browsers: MadeProgram.browsers))
                try writer.write(FlowBatch(changes: [late]))
                try hold.wait(connection)
            }
        }
        #expect(await eventually { hold.isInside })
        let asking = Task { await world.store.isClearingOwed() }
        // Time for an answer that does not wait. One that does is right however long this takes.
        try await Task.sleep(for: .milliseconds(50))
        hold.letGo()
        #expect(await asking.value)
        try await writing.value
    }

    /// The search finds nothing any more once something is cleared, and the files still have it.
    @Test func `what is cleared while it looks counts as owed`() async throws {
        let world = try await OwedWorld()
        let database = world.database
        // It is the only reader so far, so the search has it next.
        try await database.pool.read { connection in
            connection.trace { event in
                guard case let .statement(begun) = event, begun.sql.hasPrefix("SELECT DISTINCT path") else { return }
                database.debt.withLock { $0.owe(.cleared) }
            }
        }
        #expect(await world.store.isClearingOwed())
        let asked = database.debt.withLock { $0.asked }
        #expect(asked == 1, "or it did not look")
    }

    /// The day's search was made before, and the reads would stay shut until the next day's.
    @Test func `what it found and could not clear is tried again by the daily work`() async throws {
        let world = try await OwedWorld()
        try await world.store.scrubFarEnds(of: MadeProgram.browsers)
        try await world.fixture.runDay(at: 60)
        try await world.owe(.notLookedFor)
        world.disk.free(0)
        #expect(await !world.store.finishClearing())
        #expect(world.store.clearing != nil)
        #expect(await world.store.isClearingOwed())
        world.disk.free(nil)
        try await world.store.runJobs(at: Made.time(3600))
        #expect(world.store.clearing == nil)
    }

    /// The daily work and this look for the same, and one can find what came after the other had looked.
    @Test func `a search that finds nothing opens no reads that another shut meanwhile`() async throws {
        let world = try await OwedWorld()
        let store = world.store
        // It is the only reader so far, so the search has it next.
        try await world.database.pool.read { connection in
            connection.trace { event in
                guard case let .statement(begun) = event, begun.sql.hasPrefix("SELECT DISTINCT path") else { return }
                store.database.farEnds.withLock { _ = $0.close(for: .programs) }
            }
        }
        #expect(try await store.clearPrograms() == nil)
        #expect(store.clearing == .underWay)
    }
}
