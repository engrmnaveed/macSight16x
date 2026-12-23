// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Synchronization
import Testing

/// What a day's deletions cost in a file of about 1 GB and in one of about 4 GB, step by step, the week's with them,
/// and then what a compaction of the file costs and how long a read waits for it. It takes up to an hour and room for
/// 20 GB, and runs only when asked for:
///
///     SIGHT_MEASURE=flow-retention swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter FlowRetentionMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §15.11.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flow-retention"))
struct FlowRetentionMeasurementTests {
    @Test(.timeLimit(.minutes(60)), arguments: [1, 4])
    func `a day's work and the week's, and a compaction`(times: Int) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        try FullHistory(times: times).write(into: flows)
        let size = try StoreMeasurementTests.size(flows.database.url)
        StoreMeasurementTests.report("== \(times * 100_000) connections a day, a file of \(size) bytes")
        try await Self.catchUp(flows)
        for step in FlowRetentionDay.steps {
            try await Self.take(step, in: flows)
        }
        try await Self.compact(flows)
        for seconds in [0.5, 3] {
            try await Self.giveUp(flows, after: seconds)
        }
    }

    // MARK: - The day's work

    /// Saves the time ages are measured from on a day that is far behind, which looks at the oldest of everything, and
    /// then has it as it was.
    private static func catchUp(_ flows: FlowsDatabase) async throws {
        let before = try await flows.pool.write { connection in
            let row = try Row.fetchOne(connection, sql: "SELECT retained_on, retention_reference FROM flow_progress")
            try connection.execute(
                sql: "UPDATE flow_progress SET retained_on = ?, retention_reference = ?",
                arguments: [Int64(FullHistory.end), FullHistory.end - 4000 * 86400]
            )
            return try Array(#require(row).databaseValues)
        }
        var spent = Spending()
        try await spent.measure { try await retention(flows) { try $0.save(reference: FullHistory.end) } }
        StoreMeasurementTests.report("the reference, far behind: \(spent)")
        try await flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE flow_progress SET retained_on = ?, retention_reference = ?",
                arguments: StatementArguments(before)
            )
        }
    }

    /// Takes one step to its end, as the store does, and reports how many transactions it made and the one that cost
    /// the most.
    private static func take(_ step: FlowRetentionDay.Step, in flows: FlowsDatabase) async throws {
        var spent = Spending()
        switch step {
        case .browsers:
            // `FlowClearingMeasurementTests` has its figures.
            return
        case .reference:
            // Two days later, so that two days of connections and one of minutes are past their time.
            let time = FullHistory.end + 2 * 86400
            try await spent.measure { try await retention(flows) { try $0.save(reference: time) } }
        case let .expire(kind):
            var isDone = false
            while !isDone {
                isDone = try await spent.measure { try await retention(flows) { try $0.expire(kind) } }
            }
        case let .unnamed(kind):
            try await delete(kind, in: flows)
            return
        case .unnamedWeekly:
            try await spent.measure {
                try await flows.database.writeUnchecked { connection in
                    try FlowRetention(connection, classifier: MadeServices.classifier).deleteUnnamedWeekly()
                }
            }
        case .done:
            try await spent.measure { _ = try await retention(flows) { try $0.save(day: Int64(FullHistory.end)) } }
        }
        StoreMeasurementTests.report("\(step): \(spent)")
    }

    private static func delete(_ kind: FlowRetention.Unnamed, in flows: FlowsDatabase) async throws {
        var (searches, deletions) = (Spending(), Spending())
        var after = FlowRetention.Key()
        var count = 0
        while true {
            let from = after
            let found = try await searches.measure {
                try await flows.pool.read { connection in
                    try FlowRetention(connection, classifier: MadeServices.classifier).find(kind, after: from)
                }
            }
            guard let last = found.last else { break }
            count += found.count
            after = last
            try await deletions.measure { try await retention(flows) { try $0.delete(kind, found) } }
        }
        StoreMeasurementTests.report("\(kind), \(count) rows: searches \(searches); deletions \(deletions)")
    }

    private static func retention<Value: Sendable>(
        _ flows: FlowsDatabase,
        _ work: @escaping @Sendable (FlowRetention) throws -> Value
    ) async throws -> Value {
        try await flows.pool.write { try work(FlowRetention($0, classifier: MadeServices.classifier)) }
    }

    // MARK: - The compaction

    /// Compacts the file while another task reads one row again and again.
    private static func compact(_ flows: FlowsDatabase) async throws {
        let isOver = Atomic(false)
        let before = try StoreMeasurementTests.size(flows.database.url)
        var spent = Spending()
        let longest = try await withThrowingTaskGroup(of: Duration.self) { group in
            group.addTask {
                var longest = Duration.zero
                while !isOver.load(ordering: .relaxed) {
                    try await longest = max(longest, ContinuousClock().measure {
                        _ = try await flows.pool.read { connection in
                            try Int64.fetchOne(connection, sql: "SELECT next_rev FROM flow_progress")
                        }
                    })
                    try await Task.sleep(for: .milliseconds(5))
                }
                return longest
            }
            defer { isOver.store(true, ordering: .relaxed) }
            flows.database.debt.withLock { $0.owe(.aged) }
            let outcome = try await spent.measure { await flows.database.compact(by: SightDatabase.rebuild) }
            #expect(outcome == .done)
            isOver.store(true, ordering: .relaxed)
            return try await group.next() ?? .zero
        }
        let after = try StoreMeasurementTests.size(flows.database.url)
        StoreMeasurementTests.report("a compaction of \(before) bytes to \(after): \(spent); a read waited \(longest)")
    }

    /// Gives one up some seconds after it began, as a quit does, and reports how long the next write then waited.
    private static func giveUp(_ flows: FlowsDatabase, after seconds: Double) async throws {
        flows.database.debt.withLock { $0.owe(.aged) }
        let compaction = Task { await flows.database.compact(by: SightDatabase.rebuild) }
        try await Task.sleep(for: .seconds(seconds))
        let waited = try await ContinuousClock().measure {
            compaction.cancel()
            try await flows.pool.write { try $0.execute(sql: "UPDATE flow_progress SET next_rev = next_rev") }
        }
        let outcome = await compaction.value
        let log = try CrashTests.walSize(flows.database.url)
        StoreMeasurementTests.report(
            "given up after \(seconds) s: \(outcome), a write waited \(waited), the log is of \(log) bytes"
        )
    }
}

/// What some transactions took: how many they were, all of them together, and the one that took the most.
private struct Spending: CustomStringConvertible {
    private struct Cost {
        var time = Duration.zero
        var processor = 0.0
        var written: UInt64 = 0
    }

    private var count = 0
    private var total = Cost()
    private var most = Cost()

    @discardableResult
    mutating func measure<Value>(_ work: () async throws -> Value) async throws -> Value {
        let before = try StoreMeasurementTests.Usage.now()
        let started = ContinuousClock.now
        let value = try await work()
        let time = ContinuousClock.now - started
        let after = try StoreMeasurementTests.Usage.now()
        let processor = after.cpuSeconds - before.cpuSeconds
        let written = after.bytesWritten - before.bytesWritten
        count += 1
        total = Cost(
            time: total.time + time, processor: total.processor + processor, written: total.written + written
        )
        most = Cost(
            time: max(most.time, time), processor: max(most.processor, processor), written: max(most.written, written)
        )
        return value
    }

    var description: String {
        "\(count) of them, at the most \(Self.text(most)), together \(Self.text(total))"
    }

    private static func text(_ cost: Cost) -> String {
        "\(cost.time) (\(String(format: "%.3f", cost.processor)) s of CPU, \(cost.written) bytes)"
    }
}
