// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// The wall clock moved by less than a minute at pull after pull, as the reviewer walked it (store.md §7).
struct ClockWalkTests {
    /// A minute row: its start in store time and the true times of its lowest and highest readings, all in seconds
    /// since `StoreFixture.midnight`.
    struct Minute: Hashable {
        let start: Int64
        let lowest: Double?
        let highest: Double?
    }

    static func minutes(_ store: MetricsStore) async throws -> Set<Minute> {
        let midnight = Int64(StoreFixture.midnight.timeIntervalSince1970)
        return try await store.database.pool.read { connection in
            let sql = "SELECT start, lowest, highest FROM metric_1m_recent "
                + "UNION ALL SELECT start, lowest, highest FROM metric_1m"
            return try Set(Row.fetchAll(connection, sql: sql).map { row in
                let start: Int64 = row[0]
                return Minute(start: start - midnight, lowest: row[1], highest: row[2])
            })
        }
    }

    /// Pulls ten seconds after the next minute closes, by true time, after walking the wall clock by `walk`.
    static func pull(_ fixture: StoreFixture, _ sampler: WalkedSampler, walk: TimeInterval = 0) async throws {
        let now = sampler.trueTime
        fixture.clock.advance(by: (now / 60).rounded(.down) * 60 + 70 - now)
        if walk != 0 {
            sampler.walk(by: walk)
        }
        try await fixture.store.pull(from: sampler)
    }

    /// The readings taken since the last pull carry the old time; moved by the new skew they would land in the
    /// wrong minute. A pull at which the skew changed by more than two seconds takes none of them, and the minutes
    /// already written are left as they are. Store time absorbs at most a few seconds here, so each reading lies
    /// within a few seconds of its own minute.
    @Test(arguments: [50.0, -50.0, 30.0, -30.0])
    func `a clock walked by under a minute at each pull leaves every minute with its own readings`(
        walk: Double
    ) async throws {
        let fixture = try await StoreFixture()
        let sampler = WalkedSampler(clock: fixture.clock)
        for _ in 0 ..< 3 {
            try await Self.pull(fixture, sampler)
        }
        let before = try await Self.minutes(fixture.store)
        for _ in 0 ..< 8 {
            try await Self.pull(fixture, sampler, walk: walk)
        }
        for _ in 0 ..< 10 {
            try await Self.pull(fixture, sampler)
        }
        let after = try await Self.minutes(fixture.store)

        #expect(!before.isEmpty && before.isSubset(of: after), "no minute written before the walk was rewritten")
        let slack = 6.0
        for minute in after {
            let start = Double(minute.start)
            #expect((minute.lowest ?? start) >= start - slack, "minute \(start) holds an earlier reading")
            #expect((minute.highest ?? start) < start + 60 + slack, "minute \(start) holds a later reading")
        }
        let newest = after.map(\.start).max() ?? 0
        #expect(newest >= Int64(sampler.trueTime) - 180, "recording carries on after the walk")
    }
}
