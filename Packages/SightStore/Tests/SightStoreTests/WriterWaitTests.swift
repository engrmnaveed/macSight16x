// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore
import Testing

/// How long a pull waits for the database's writer (store.md §5), on a clock that the test moves.
@Suite(.timeLimit(.minutes(25)))
struct WriterWaitTests {
    private static func hold(_ hold: Hold, _ database: SightDatabase) async -> Task<Void, any Error> {
        let holding = Task { try await database.pool.writeWithoutTransaction { try hold.wait($0) } }
        #expect(await eventually { hold.isInside })
        return holding
    }

    /// Writes one number, so that what was written can be told.
    private static func write(_ number: Int, to database: SightDatabase, within wait: WriterWait) async throws {
        try await database.pool.write(within: wait) { connection in
            try connection.execute(sql: "INSERT INTO written VALUES (?)", arguments: [number])
        }
    }

    private static func written(_ database: SightDatabase) async throws -> [Int] {
        // In the writer's queue, so after every write that was asked for.
        try await database.pool.write { try Int.fetchAll($0, sql: "SELECT number FROM written ORDER BY number") }
    }

    private static func database() async throws -> FlowsDatabase {
        let flows = try await FlowsDatabase.make(withGraph: false)
        try await flows.pool.write { try $0.execute(sql: "CREATE TABLE written (number INTEGER)") }
        return flows
    }

    /// Two transactions of one pull, each of which waits for something else. The second has what the first left.
    @Test func `the wait is one for all the transactions of a pull`() async throws {
        let flows = try await Self.database()
        let clock = HandClock()
        let wait = WriterWait(.seconds(10), on: clock)

        var hold = Hold()
        var holding = await Self.hold(hold, flows.database)
        async let first: Void = Self.write(1, to: flows.database, within: wait)
        #expect(await eventually { clock.waiting == [.seconds(10)] })
        clock.advance(by: .seconds(7))
        hold.letGo()
        try await holding.value
        try await first

        hold = Hold()
        holding = await Self.hold(hold, flows.database)
        let second = Task { try await Self.write(2, to: flows.database, within: wait) }
        #expect(await eventually { clock.waiting == [.seconds(3)] })
        clock.advance(by: .seconds(3))
        await #expect(throws: DatabaseError.self) { try await second.value }
        #expect(hold.isInside, "it did not wait for its turn")
        hold.letGo()
        try await holding.value
        #expect(try await Self.written(flows.database) == [1])
    }

    /// The limit is on the waiting. What was begun is not cut off, and nothing says that it was.
    @Test func `a transaction that has begun runs to its end, however long it takes`() async throws {
        let flows = try await Self.database()
        let clock = HandClock()
        let wait = WriterWait(.seconds(10), on: clock)
        let hold = Hold()
        let writing = Task {
            try await flows.pool.write(within: wait) { connection in
                try hold.wait(connection)
                try connection.execute(sql: "INSERT INTO written VALUES (1)")
            }
        }
        #expect(await eventually { hold.isInside && clock.waiting == [.seconds(10)] })
        clock.advance(by: .seconds(60))
        #expect(await eventually { clock.waiting.isEmpty })
        hold.letGo()
        try await writing.value
        #expect(try await Self.written(flows.database) == [1])
    }

    @Test func `in a cancelled task it waits no longer, and nothing is written`() async throws {
        let flows = try await Self.database()
        let clock = HandClock()
        let hold = Hold()
        let holding = await Self.hold(hold, flows.database)
        let writing = Task { try await Self.write(1, to: flows.database, within: WriterWait(.seconds(10), on: clock)) }
        #expect(await eventually { clock.waiting == [.seconds(10)] })
        writing.cancel()
        await #expect(throws: CancellationError.self) { try await writing.value }
        #expect(hold.isInside)
        #expect(await eventually { clock.waiting.isEmpty }, "and no wait is left behind")
        hold.letGo()
        try await holding.value
        #expect(try await Self.written(flows.database).isEmpty)
    }

    /// The time is up while the transaction waits, and it is over for another reason.
    @Test func `a write that fails says why`() async throws {
        let flows = try await Self.database()
        let wait = WriterWait(.seconds(10), on: HandClock())
        let error = await #expect(throws: DatabaseError.self) {
            try await flows.pool.write(within: wait) { try $0.execute(sql: "INSERT INTO nowhere VALUES (1)") }
        }
        #expect(error?.resultCode == .SQLITE_ERROR)
    }
}
