// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import GRDB
@testable import SightFlows
@testable import SightStore
import Testing

/// Both sizes play a whole hour. For figures run the measurement alone in a release build so other tests' allocations
/// and writes do not count against it.
///
///     SIGHT_MEASURE=flows swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter HeavyHourTests/measure
@Suite(.serialized, .timeLimit(.minutes(15)))
struct HeavyHourTests {
    @Test func `small hour`() async throws {
        try await play(count: 1000, measuring: false)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flows"))
    func measure() async throws {
        try await play(count: 10000, measuring: true)
    }

    private func play(count: Int, measuring: Bool) async throws {
        let hour = HeavyHour(count: count)
        try #require(hour.lives.count == count)
        hour.audit()
        let folder = try TemporaryFolder()
        let file = folder.file("Sight.sqlite")
        let before = measuring ? try StoreMeasurementTests.Usage.now() : nil
        let began = ContinuousClock.now
        var memory: [Int] = []
        var lost = 0
        let first = try await SightDatabase.open(at: file)
        do {
            defer { first.close() }
            let store = FlowStore(database: first, clock: HandClock())
            lost = try await replay(hour, store, 0 ... 1800, measuring, &memory)
            try hour.searchFiles(at: file, .beforeRestart)
        }
        let database = try await SightDatabase.open(at: file)
        defer { database.close() }
        let store = FlowStore(database: database, clock: HandClock())
        lost += try await replay(hour, store, 1830 ... 3600, measuring, &memory)
        let elapsed = ContinuousClock.now - began
        let after = measuring ? try StoreMeasurementTests.Usage.now() : nil
        #expect(lost > 0 && lost == hour.lives.count { $0.program.omitted == .lostSession })
        if let before, let after {
            let wal = try CrashTests.walSize(file)
            try await database.pool.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
            let size = try StoreMeasurementTests.size(file)
            try #require(memory.count == 60)
            let growth = memory[59] - memory[9]
            StoreMeasurementTests.report("""
            \(count) connections in \(elapsed), \(after.cpuSeconds - before.cpuSeconds) s of CPU, load \(Spending.load)
            \(after.bytesWritten - before.bytesWritten) bytes written, log \(wal) bytes before checkpoint
            \(size) bytes after checkpoint, \(Double(size) / Double(count)) per connection
            bytes in use by minute \(memory), growth from minute 10 to 60 \(growth)
            """)
            #expect(growth <= 2_000_000)
        }
        try await hour.check(store)
        try hour.searchFiles(at: file, .finished)
    }

    private func replay(
        _ hour: HeavyHour,
        _ store: FlowStore,
        _ span: ClosedRange<Int>,
        _ measuring: Bool,
        _ memory: inout [Int]
    ) async throws -> Int {
        var run = HeavyHourRun(hour, store, at: span.lowerBound)
        try await run.start()
        for second in hour.looks where span.contains(second) {
            if second == 50 {
                try await hour.checkSignatures(in: store, known: false)
            }
            try await run.look(at: second)
            if second == 60 {
                try await hour.checkSignatures(in: store, known: true)
            }
            guard second > 0, second.isMultiple(of: 60) else { continue }
            if second - span.lowerBound >= 900 {
                try await store.runJobs(at: Made.time(Double(second)))
            }
            if measuring {
                var statistics = malloc_statistics_t()
                malloc_zone_statistics(nil, &statistics)
                memory.append(Int(statistics.size_in_use))
                // No look and no timer ran in the minute in the middle of sleep.
                if second == HeavyHour.sleep.lowerBound {
                    memory.append(Int(statistics.size_in_use))
                }
            }
        }
        try await run.stop()
        return run.core.counts.farEndsNotKept.sessionMayBeLost
    }
}
