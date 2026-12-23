// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// What the flow store's jobs cost on a busy day, and how fast the roll-ups read. It takes some minutes and runs only
/// when asked for:
///
///     SIGHT_MEASURE=flow-jobs swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter FlowJobMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §15.10.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flow-jobs"))
struct FlowJobMeasurementTests {
    @Test(.timeLimit(.minutes(30)), arguments: [false, true, false, true])
    func `a busy day, without the jobs and with them`(withJobs: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let batches = try BusyDay(fixture).batches()
        let clock = ContinuousClock()
        var calls: [Duration] = []
        let before = try StoreMeasurementTests.Usage.now()
        let time = try await clock.measure {
            for (second, batch) in batches {
                try await fixture.store.write(batch)
                guard withJobs, second.truncatingRemainder(dividingBy: 60) == 0 else { continue }
                try await calls.append(clock.measure {
                    try await fixture.store.runJobs(at: Made.time(second))
                })
            }
        }
        let after = try StoreMeasurementTests.Usage.now()
        let seconds = String(format: "%.2f", after.cpuSeconds - before.cpuSeconds)
        try StoreMeasurementTests.report("""
        jobs \(withJobs): \(after.bytesWritten - before.bytesWritten) bytes written, \(seconds) s of CPU, \(time) in \
        all; longest call \(calls.max() ?? .zero); \(StoreMeasurementTests.size(fixture.flows.database.url)) bytes
        """)
        if withJobs {
            try await Self.read(fixture)
        }
    }

    private static func read(_ fixture: FlowStoreFixture) async throws {
        let store = fixture.store
        let day = Made.time(0) ..< Made.time(BusyDay.seconds)
        let lastHour = Made.time(BusyDay.seconds - 3600) ..< Made.time(BusyDay.seconds)
        for _ in 0 ..< 2 {
            let clock = ContinuousClock()
            var entries = 0
            let hour = try await clock.measure { entries = try await store.minutes(in: lastHour).entries.count }
            let minutes = try await clock.measure { _ = try await store.minutes(in: day) }
            let hours = try await clock.measure { _ = try await store.hours(in: day) }
            let missing = try await clock.measure { _ = try await store.missingConnections(in: day) }
            StoreMeasurementTests.report("""
            read: an hour of minutes \(hour) (\(entries) entries), a day of them \(minutes), a day of hours \(hours), \
            what a day lacks \(missing)
            """)
        }
        let rows = try await fixture.rows("""
        SELECT (SELECT count(*) FROM flow_minute), (SELECT count(*) FROM flow_hour),
          (SELECT sum(connections) FROM flow_minute)
        """)
        StoreMeasurementTests.report("minutes, hours and connections counted: \(rows)")
    }
}
