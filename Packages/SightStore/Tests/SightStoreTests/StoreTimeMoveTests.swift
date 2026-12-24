// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightFlows
@testable import SightStore
import Testing

/// Moving what the flow tables hold to a corrected store time (store.md §7). It is part of the write that saves the
/// clock, so whatever the rows are, it must never be refused: the store's clock would stand still.
@Suite(.timeLimit(.minutes(5)))
struct StoreTimeMoveTests {
    /// The error that ends a transaction whose work is only looked at.
    private struct Undone: Error {}

    /// A store that has seen a made-up afternoon, a run that goes on, and no roll-up yet.
    private static func seen(_ seed: UInt64) async throws -> TimedStore {
        let time = try await TimedStore.make()
        var afternoon = PipelineAfternoon(seed: seed, by: time)
        try await afternoon.run(over: time.store, time.flows)
        return time
    }

    private static func move(from: Double, through: Double, by seconds: Double) throws -> StoreTimeMove {
        let state = ClockGuard.step(
            ClockState(lastStoreTime: 0),
            now: ClockReading(wall: Made.time(from), monotonic: 0)
        ).state
        return try StoreTimeMove(#require(StoreLife(state)), at: through - from - 60, by: seconds)
    }

    /// Wherever what moves begins and ends, though a run, a gap or a connection lies across it, and wherever it lands.
    @Test(arguments: UInt64(0) ..< 3)
    func `no rule of the tables refuses a move`(seed: UInt64) async throws {
        let time = try await Self.seen(seed)
        var random = SeededGenerator(state: seed)
        var moves: [StoreTimeMove] = []
        for _ in 0 ..< 150 {
            let from = Double.random(in: -100 ... 1000, using: &random)
            let through = from + Double.random(in: 0 ... 1000, using: &random)
            let seconds = Double.random(in: -2000 ... 2000, using: &random).rounded()
            try moves.append(Self.move(from: from, through: through, by: seconds))
        }
        for move in moves {
            await #expect(throws: Undone.self, "\(move)") {
                try await time.flows.pool.write { connection in
                    let next = try #require(try Int64.fetchOne(connection, sql: StoreSQL.nextRevision))
                    try move.run(connection)
                    #expect(try #require(try Int64.fetchOne(connection, sql: StoreSQL.nextRevision)) >= next)
                    #expect(try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").isEmpty)
                    throw Undone()
                }
            }
        }
    }

    @Test(arguments: UInt64(3) ..< 6, [3600.0, -3600.0, 40.0, 433.0])
    func `a move there and back leaves everything as it was`(seed: UInt64, seconds: Double) async throws {
        let time = try await Self.seen(seed)
        let before = try await StoredFlows(time.flows.database)
        let (there, back) = try (
            Self.move(from: 0, through: 2000, by: seconds),
            Self.move(from: seconds, through: 2000 + seconds, by: -seconds)
        )
        try await time.flows.pool.write { try there.run($0) }
        let moved = try await StoredFlows(time.flows.database)
        #expect(!moved.differences(from: before).isEmpty)
        try await time.flows.pool.write { try back.run($0) }
        #expect(try await StoredFlows(time.flows.database).differences(from: before) == [])
    }

    /// A reader's cursor and the roll-ups go by revisions.
    @Test func `every connection that moves takes a new revision, in the order it had`() async throws {
        let time = try await Self.seen(7)
        let before = try await time.store.changes(after: 0, limit: 10000)
        let count = before.records.count
        #expect(count > 100)
        let move = try Self.move(from: 0, through: 2000, by: -3600)
        try await time.flows.pool.write { try move.run($0) }
        let after = try await time.store.changes(after: before.revision, limit: 10000)
        #expect(after.records.map(\.facts.connection) == before.records.map(\.facts.connection))
        #expect(after.records.map(\.revision) == (1 ... Int64(count)).map { before.revision + $0 })
        #expect(try await time.number("SELECT next_rev FROM flow_progress") == before.revision + Int64(count) + 1)
        for (old, new) in zip(before.records, after.records) {
            #expect(new.facts.firstSeen == old.facts.firstSeen.addingTimeInterval(-3600))
            #expect(new.facts.end?.time == old.facts.end?.time.addingTimeInterval(-3600))
        }
    }

    /// What an earlier run of the app left, and what lies ahead of the clock, stays.
    @Test func `what was stored before stays, and so does what a wrong clock put ahead`() async throws {
        let time = try await TimedStore.make()
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 3)
        let before = try await StoredFlows(time.flows.database)
        for move in try [
            Self.move(from: 200, through: 500, by: -3600), Self.move(from: -500, through: -1, by: 3600),
        ] {
            try await time.flows.pool.write { try move.run($0) }
            #expect(try await StoredFlows(time.flows.database).differences(from: before) == [])
        }
    }

    /// Two gaps, the first of which moves to where the second began, and a minute that moves to where the next stood.
    @Test func `rows that are found by their time pass each other`() async throws {
        let time = try await TimedStore.make()
        var bench = await time.bench(1)
        try await time.pass(&bench, minutes: 5)
        try await time.flows.pool.write { connection in
            for start in [100, 160, 220.0] {
                try connection.execute(
                    sql: "INSERT INTO flow_gap (source, stream, start, finish, reason) VALUES (0, 0, ?1, ?1 + 10, 2)",
                    arguments: [Made.time(start).stored]
                )
            }
        }
        let minutes = try await time.times("minute", of: "flow_coverage")
        #expect(minutes.count == 6)
        for (seconds, first) in [(60.0, 60.0), (-120, -60)] {
            let move = try Self.move(from: first - seconds, through: 1000, by: seconds)
            try await time.flows.pool.write { try move.run($0) }
            #expect(try await time.times("start, finish", of: "flow_gap") == [
                [100 + first, 110 + first], [160 + first, 170 + first], [220 + first, 230 + first],
            ])
            #expect(try await time.times("minute", of: "flow_coverage") == minutes.map { [$0[0].map { $0 + first }] })
        }
    }
}
