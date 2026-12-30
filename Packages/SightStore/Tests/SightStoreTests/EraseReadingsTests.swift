// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// What an erase of the vitals leaves of the sampler's last hour: no reading from before it, in no row, the one of the
/// minute it falls in included; and every reading since (store.md §6). The sampler's values are the times at which it
/// read, so a row says itself what is in it.
@Suite(.timeLimit(.minutes(25)))
struct EraseReadingsTests {
    /// How often a source is read, and by how much the wall clock was set while Sight ran, before the erase.
    static let sources: [(every: Double, set: Double)] = [
        (1, 0), (1, 30), (1, 3600), (1, -3600),
        (10, 0), (10, 30), (10, 3600), (10, -3600),
        (300, 0), (300, 30), (300, 3600), (300, -3600),
    ]

    @Test(.serialized, arguments: Self.sources, [0.0, 5.0, 30.0, 55.5])
    func `no row after an erase holds a reading from before it`(
        source: (every: Double, set: Double),
        second: Double
    ) async throws {
        let fixture = try await StoreFixture()
        let sampler = WalkedSampler(clock: fixture.clock, every: source.every)
        fixture.clock.advance(by: 10)
        try await fixture.pull(20, from: sampler)
        sampler.walk(by: source.set)
        try await fixture.pull(40, from: sampler)
        // The pulls come ten seconds into each minute; this is the minute after the last one's.
        fixture.clock.advance(by: second - 10)
        let erased = sampler.trueTime
        #expect(try await fixture.store.eraseAll() == .erased)
        fixture.clock.advance(by: second < 10 ? 10 - second : 70 - second)
        try await fixture.pull(10, from: sampler)

        let held = try await #require(fixture.store.held())
        let first = (erased / source.every).rounded(.up) * source.every
        #expect(held.earliest == first, "the first reading since the erase, and none from before it")
        #expect(held.readings == Int((held.latest - first) / source.every) + 1, "and each one after it")
        #expect(held.latest > sampler.trueTime - 130 - source.every)
        #expect(try await fixture.dump("metric_gap").isEmpty, "Sight ran all the time")
    }

    /// For fifteen minutes after a start the store writes nothing, and follows the wall clock wherever it is set. An
    /// erase in that time, and then the clock put right by some seconds, an hour or a month.
    @Test(arguments: [10.0, 300.0], [0.0, 30.0, -30.0, -3600.0, -2_592_000.0])
    func `an erase soon after a start leaves nothing from before it and records on`(
        every: Double,
        set: Double
    ) async throws {
        let fixture = try await StoreFixture()
        fixture.clock.advance(by: 10)
        try await fixture.pull(30, from: WalkedSampler(clock: fixture.clock))
        let store = try await fixture.reopened()
        let sampler = WalkedSampler(clock: fixture.clock, every: every)
        let settled = sampler.trueTime + 900
        try await fixture.pull(5, from: sampler, into: store)
        fixture.clock.advance(by: 25)
        let erased = sampler.trueTime
        #expect(try await store.eraseAll() == .erased)
        fixture.clock.advance(by: 5)
        sampler.walk(by: set)
        fixture.clock.advance(by: 30)
        try await fixture.pull(40, from: sampler, into: store)

        let held = try await #require(store.held())
        #expect(held.earliest >= erased)
        // Where store time goes back with the clock, the store begins again when the fifteen minutes are over, erase or
        // not. Elsewhere it has the readings since the erase, but for those of a minute after a clock set back.
        let begins = set < -60 ? settled : erased + (set < 0 ? 60 : 0)
        #expect(held.earliest <= begins + every, "it records again, wherever the clock was set")
        #expect(held.readings == Int((held.latest - held.earliest) / every) + 1)
        #expect(held.latest > sampler.trueTime - 130 - every)
        #expect(try await fixture.dump("metric_gap").isEmpty, "Sight ran since the erase")
    }

    /// An erase takes the rows away, and Sight runs on. Of the time before the next reading nothing is known, and it
    /// is no time in which Sight did not run. No reading falls on the start of the minute here. The second is an erase
    /// in the first minutes after a start.
    @Test(arguments: [7.0, 300.0], [false, true])
    func `an erase is not recorded as a time when Sight did not run`(every: Double, isNewRun: Bool) async throws {
        let fixture = try await StoreFixture()
        fixture.clock.advance(by: 10)
        try await fixture.pull(30, from: WalkedSampler(clock: fixture.clock))
        #expect(try await fixture.count("metric_gap") == 0)
        let store = isNewRun ? try await fixture.reopened() : fixture.store
        let sampler = WalkedSampler(clock: fixture.clock, every: every)
        try await fixture.pull(6, from: sampler, into: store)
        fixture.clock.advance(by: 25)
        #expect(try await store.eraseAll() == .erased)
        fixture.clock.advance(by: 35)
        try await fixture.pull(20, from: sampler, into: store)
        #expect(try await fixture.dump("metric_gap").isEmpty)
        #expect(try await store.held() != nil, "it records again")
    }
}

/// What the minutes' rows hold together.
private struct HeldReadings: Equatable {
    var earliest: Double
    var latest: Double
    var readings: Int
}

private extension MetricsStore {
    /// The earliest and the latest value in the minutes' rows, and how many readings they are made of.
    func held() async throws -> HeldReadings? {
        try await database.pool.read { connection in
            let row = try Row.fetchOne(connection, sql: """
            SELECT min(lowest) AS earliest, max(highest) AS latest, sum(readings) AS readings
            FROM (SELECT lowest, highest, readings FROM metric_1m_recent UNION ALL
                  SELECT lowest, highest, readings FROM metric_1m)
            """)
            guard let earliest: Double = row?["earliest"], let latest: Double = row?["latest"] else { return nil }
            return HeldReadings(earliest: earliest, latest: latest, readings: row?["readings"] ?? 0)
        }
    }
}
