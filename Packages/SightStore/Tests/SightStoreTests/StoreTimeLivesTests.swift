// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightFlows
@testable import SightStore
import Testing

/// Made-up lives of Sight: starts one after another, short and long, each with a clock that may be wrong by seconds,
/// hours or weeks, and may be set again meanwhile. Whatever the clock does, what the store promises of its time holds
/// (store.md §7).
/// One case runs after another, so that the time a case is said to take is its own.
@Suite(.serialized, .timeLimit(.minutes(25)))
struct StoreTimeLivesTests {
    /// How far off a clock is set: right half of the time.
    private static func error(_ random: inout SeededGenerator) -> Double {
        switch Int.random(in: 0 ..< 8, using: &random) {
        case 0: .random(in: -100 ... 100, using: &random)
        case 1: .random(in: -30 * 3600 ... 30 * 3600, using: &random)
        case 2, 3: .random(in: -20 * 86400 ... 20 * 86400, using: &random)
        default: 0
        }
    }

    /// When each run began that will never move again, by its row.
    private static func settled(_ time: TimedStore) async throws -> [Int64: Double] {
        try await time.flows.pool.read { connection in
            let rows = try Row.fetchAll(connection, sql: "SELECT id, started FROM flow_run WHERE offset_settled = 1")
            return Dictionary(uniqueKeysWithValues: rows.map { ($0["id"], $0["started"]) })
        }
    }

    @Test(arguments: UInt64(0) ..< 20)
    func `what the store promises of its time holds whatever the clock does`(seed: UInt64) async throws {
        var random = SeededGenerator(state: seed)
        var time = try await TimedStore.make(aheadBy: Self.error(&random))
        var (settled, revision): ([Int64: Double], Int64) = ([:], 0)
        for life in 1 ... 10 {
            let began = time.elapsed
            var bench = await time.bench(life)
            // Every third is long enough to settle.
            for _ in 0 ..< Int.random(in: life.isMultiple(of: 3) ? 16 ... 25 : 1 ... 18, using: &random) {
                if Int.random(in: 0 ..< 8, using: &random) == 0 {
                    time.setWall(aheadBy: Self.error(&random))
                }
                // A write the store refuses would fail here, or be counted.
                try await time.pass(&bench, minutes: 1)
                try await holds(time, sinceStart: time.elapsed - began)

                let now = try await Self.settled(time)
                #expect(settled.allSatisfy { now[$0.key] == $0.value }, "what is settled never moves")
                settled = now
                let next = try #require(try await time.number("SELECT next_rev FROM flow_progress"))
                #expect(next >= revision)
                revision = next
            }
            #expect(bench.core.counts.writesFailed == 0)
            #expect(bench.core.counts.changesRefused == 0)
            if Bool.random(using: &random) {
                _ = await bench.quit()
            }
            time = try await time.relaunched(after: .random(in: 1 ... 7200, using: &random))
            if Bool.random(using: &random) {
                time.setWall(aheadBy: Self.error(&random))
            }
        }
        #expect(settled.count >= 3)
        let broken = try await time.flows.pool.read { connection in
            try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
        }
        #expect(broken == 0)
    }

    /// The run that is going on stands where store time says it began, but for two seconds, and for the drift that
    /// store time takes in once it is settled, at most a minute an hour. Where that is backward, the pipeline's time
    /// stands still meanwhile, so what was read last may be ahead by as much.
    private func holds(_ time: TimedStore, sinceStart seconds: Double) async throws {
        let runs = try await time.times("id, started, read_through", of: "flow_run")
        let run = try #require(runs.last)
        let now = try #require(time.storeTime)
        let began = try #require(run[1])
        let read = try #require(run[2])
        let most = 2.001 + seconds / 60
        #expect(abs(now - seconds - began) <= most, "\(seconds) seconds, \(run), \(now)")
        #expect(read <= now + most, "\(seconds) seconds, \(run), \(now)")
    }
}
