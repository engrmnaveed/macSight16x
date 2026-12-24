// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization
import Testing

/// Keeps the pool of threads that all tasks share full, as an app at work or a whole test run does: twice as many tasks
/// as it has threads, each of which gives way every millisecond. So a task has its turn soon, and what needs a thread
/// that the pool leaves free has none.
///
/// They have the priority of what a person waits for. Tasks of a lower one keep nothing of that priority waiting.
final class BusyPool: Sendable {
    /// When the pool is left free, though the work is not over. It is a ceiling for a fault, not a time that the work
    /// is held to. The work has a higher priority than the other tests, so it does not wait behind them as they do
    /// behind each other, and needs less than they are given (`Waits`).
    private static let ceiling = Duration.seconds(600)

    /// How many threads such tasks hold at this moment, whichever test they are of. One that gives way holds none.
    private static let atWork = Atomic<Int>(0)

    private let isOver = Atomic<Bool>(false)

    /// Does some work while the pool is full, and fails where it was over only once the pool was left free.
    static func during<Value: Sendable>(
        sourceLocation: SourceLocation = #_sourceLocation,
        _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let threads = ProcessInfo.processInfo.activeProcessorCount
        let deadline = ContinuousClock.now + ceiling
        let pool = BusyPool()
        for _ in 0 ..< 2 * threads {
            Task.detached(priority: .high) { await pool.keepBusy(until: deadline) }
        }
        let value = try await Task.detached(priority: .high) {
            defer { pool.isOver.store(true, ordering: .relaxed) }
            // This task has one of the threads itself. Where the pool is held to fewer than the Mac has, or shared with
            // other tests, that many may never be counted, and it is full all the same.
            let settled = ContinuousClock.now + .seconds(5)
            while atWork.load(ordering: .relaxed) < threads - 1, ContinuousClock.now < settled {
                await Task.yield()
            }
            return try await work()
        }.value
        if ContinuousClock.now >= deadline {
            Issue.record("It was over only once the pool was left free", sourceLocation: sourceLocation)
        }
        return value
    }

    private func keepBusy(until deadline: ContinuousClock.Instant) async {
        while !isOver.load(ordering: .relaxed), ContinuousClock.now < deadline {
            Self.atWork.add(1, ordering: .relaxed)
            let next = ContinuousClock.now + .milliseconds(1)
            while ContinuousClock.now < next {}
            Self.atWork.subtract(1, ordering: .relaxed)
            await Task.yield()
        }
    }
}
