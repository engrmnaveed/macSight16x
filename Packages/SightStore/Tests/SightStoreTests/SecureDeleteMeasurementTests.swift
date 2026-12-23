// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// What it costs to leave nothing of what was cleared in the database's files: overwriting everything deleted
/// (`secure_delete = ON`) on ordinary writes, against the system's own setting, which clears what is deleted inside a
/// page but leaves a freed page as it was (`FAST`); and rebuilding the files after a scrub. It takes some minutes and
/// runs only when asked for:
///
///     SIGHT_MEASURE=secure-delete swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter SecureDeleteMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §15.8.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "secure-delete"))
struct SecureDeleteMeasurementTests {
    private static let settings = ["FAST", "ON", "FAST", "ON"]

    private static func set(_ setting: String, _ pool: DatabasePool) async throws {
        try await pool.writeWithoutTransaction { try $0.execute(sql: "PRAGMA secure_delete = \(setting)") }
    }

    // MARK: - Ordinary writes

    /// 100,000 connections, each opened in one commit and ended in a later one, 20 opened a commit.
    @Test(.timeLimit(.minutes(30))) func `a hundred thousand connections`() async throws {
        for setting in Self.settings {
            let fixture = try await FlowStoreFixture.make()
            try await Self.set(setting, fixture.flows.pool)
            let batches = try LongDay(fixture).batches(100_000, opening: 20)
            let before = try StoreMeasurementTests.Usage.now()
            let started = ContinuousClock.now
            for batch in batches {
                try await fixture.store.write(batch)
            }
            let time = ContinuousClock.now - started
            let after = try StoreMeasurementTests.Usage.now()
            let written = after.bytesWritten - before.bytesWritten
            let seconds = String(format: "%.2f", after.cpuSeconds - before.cpuSeconds)
            StoreMeasurementTests.report(
                "\(setting): \(batches.count) commits, \(written) bytes written, \(seconds) s of CPU, \(time) in all"
            )
        }
    }

    /// One more day of vitals after a year of them, with every job.
    @Test(.timeLimit(.minutes(30))) func `a day of 250 vitals series`() async throws {
        for setting in Self.settings {
            let fixture = try await StoreFixture()
            let provider = try await Self.pastYear(fixture)
            try await Self.set(setting, fixture.store.database.pool)
            try await StoreMeasurementTests.measureDay(fixture, provider: provider)
        }
    }

    private static func pastYear(_ fixture: StoreFixture) async throws -> GeneratedProvider {
        let metrics = GeneratedProvider.metrics(250)
        let provider = GeneratedProvider(clock: fixture.clock, metrics: metrics, interval: 60)
        try await fixture.simulate(provider, for: 1800, pullEvery: 1800)
        try await StoreMeasurementTests.writePastYear(fixture, before: fixture.clock.wall)
        try await fixture.simulate(provider, for: 4 * StoreMeasurementTests.day, pullEvery: 1800)
        return provider
    }

    // MARK: - Clearing

    /// What a scrub of a browser's connections leaves in the file, and what the compaction after it leaves and costs.
    @Test(.timeLimit(.minutes(30))) func `what a scrub leaves, and what a compaction does`() async throws {
        for setting in ["FAST", "ON"] {
            for count in [6000, 100_000] {
                let fixture = try await FlowStoreFixture.make(rebuild: { _ in
                    throw DatabaseError(resultCode: .SQLITE_BUSY)
                })
                try await Self.set(setting, fixture.flows.pool)
                for batch in try LongDay(fixture).batches(count) {
                    try await fixture.store.write(batch)
                }
                let clock = ContinuousClock()
                let scrub = try await clock.measure {
                    try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")])
                    await fixture.flows.database.emptyLog()
                }
                let left = try LongDay.copies(in: fixture)
                let compaction = await clock.measure {
                    #expect(await fixture.flows.database.compact(by: SightDatabase.rebuild) == .done)
                }
                let after = try LongDay.copies(in: fixture)
                StoreMeasurementTests.report(
                    "\(setting), \(count) connections: scrub \(scrub), left \(left); "
                        + "compaction \(compaction), left \(after)"
                )
            }
        }
    }

    /// What revisions to a browser leave until the compaction they owe.
    @Test(.timeLimit(.minutes(30))) func `what revisions leave until the compaction`() async throws {
        for setting in ["FAST", "ON"] {
            for count in [6000, 100_000] {
                let fixture = try await FlowStoreFixture.make()
                try await Self.set(setting, fixture.flows.pool)
                for batch in try LongDay(fixture, .revised).batches(count) {
                    try await fixture.store.write(batch)
                }
                let left = try LongDay.copies(in: fixture)
                let compaction = await fixture.store.compactIfOwed()
                let after = try LongDay.copies(in: fixture)
                StoreMeasurementTests.report(
                    "\(setting), \(count) connections, four in five revised: left \(left); \(compaction), left \(after)"
                )
            }
        }
    }

    /// A compaction of a database at its budget, with its copy in a file and in memory.
    @Test(.timeLimit(.minutes(30))) func `compacting a year of 250 vitals series`() async throws {
        let fixture = try await StoreFixture()
        _ = try await Self.pastYear(fixture)
        let pool = fixture.store.database.pool
        for place in ["file", "memory", "file", "memory"] {
            let size = try StoreMeasurementTests.size(fixture.databaseURL)
            let written = try StoreMeasurementTests.Usage.now().bytesWritten
            let (time, memory) = try await MemoryPeak.during {
                try await ContinuousClock().measure {
                    _ = try await pool.barrierWriteWithoutTransaction { connection in
                        if place == "file" {
                            try SightDatabase.rebuild(connection)
                        } else {
                            try connection.execute(sql: StoreSQL.vacuum)
                        }
                        return try SightDatabase.truncateWAL(connection)
                    }
                }
            }
            let wrote = try StoreMeasurementTests.Usage.now().bytesWritten - written
            StoreMeasurementTests.report(
                "\(size) bytes, copy in \(place): \(time), \(wrote) bytes written, memory \(memory)"
            )
        }
    }
}
