// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals

/// A store over a fresh database in a temporary folder, a hand-moved clock, and a scripted sampler.
struct StoreFixture {
    /// 2026-12-04 00:00:00 UTC.
    static let midnight = Date(timeIntervalSince1970: 1_796_342_400)

    let folder: TemporaryFolder
    let clock: ManualStoreClock
    let provider: ScriptedProvider
    let store: MetricsStore

    init(start: Date = Self.midnight, retention: StoreRetention = .standard) async throws {
        folder = try TemporaryFolder()
        clock = ManualStoreClock(wall: start)
        provider = ScriptedProvider(clock: clock)
        store = try await MetricsStore.open(at: folder.file("Sight.sqlite"), retention: retention, clock: clock)
    }

    var databaseURL: URL {
        folder.file("Sight.sqlite")
    }

    /// The same database, opened again by a new store, as after a relaunch.
    func reopened() async throws -> MetricsStore {
        try await MetricsStore.open(at: databaseURL, retention: store.retention, clock: clock)
    }

    static func at(_ seconds: TimeInterval) -> Date {
        midnight.addingTimeInterval(seconds)
    }

    /// Points every `interval` seconds from `start` up to, not including, `end`, made by `value`.
    static func points(
        from start: TimeInterval,
        to end: TimeInterval,
        every interval: TimeInterval,
        value: (TimeInterval) -> Observed<Double> = { .known($0) }
    ) -> [MetricPoint] {
        stride(from: start, to: end, by: interval).map { MetricPoint(time: at($0), value: value($0)) }
    }

    /// Reads raw rows of a table, for checks the history API does not show.
    func count(_ table: String) async throws -> Int {
        try await store.database.pool.read { connection in
            try Int.fetchOne(connection, sql: "SELECT count(*) FROM " + table) ?? 0
        }
    }
}

/// A source that reads its one metric on a rule.
struct TestSource {
    let id: MetricSourceID
    let metric: MetricID

    static let disk = TestSource(id: "disk", metric: MetricID("disk.free"))
    static let cpu = TestSource(id: "cpu", metric: MetricID("cpu.user.share"))

    func capabilities(_ rule: SamplingRule) -> SourceCapabilities {
        SourceCapabilities(coverage: [metric.name: .exact], rule: rule)
    }
}
