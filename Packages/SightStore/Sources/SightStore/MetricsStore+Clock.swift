// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB

/// The steps of the store's clock (store.md §7).
extension MetricsStore {
    /// Steps the clocks, first asking whether the history is clear where store time would move back to.
    func stepClock(_ stored: StoreProgress, now: ClockReading) async throws(StoreError) -> ClockGuard.Step {
        let clear = try await wallIsClear(ClockGuard.backwardCandidate(stored.clock, now: now), stored)
        let step = ClockGuard.step(stored.clock, now: now, wallIsClear: clear)
        // In the first minutes after a start the skew does not change: store time goes back with the wall clock.
        if step.skewChanged || now.wall < continuityFrom ?? .distantPast {
            continuityFrom = now.wall
        }
        return step
    }

    /// Whether store time may move back to a wall-clock time: the store holds no row in the 48 hours after it, and it
    /// is not so far back that the fifteen-minute tier's retention would delete what is recorded there. `nil` asks
    /// nothing.
    private func wallIsClear(_ candidate: Double?, _ stored: StoreProgress) async throws(StoreError) -> Bool {
        guard let candidate else { return false }
        let start = Int64(candidate.rounded(.down))
        if let reference = stored.retentionReference, Double(start) < reference - Double(retention.quarterHourSeconds) {
            return false
        }
        guard !database.isClosed else { throw .closed }
        do {
            return try await database.pool.read { connection in
                try !(Bool
                    .fetchOne(connection, sql: StoreSQL.anyRowBetween, arguments: [start, start + 2 * 86400]) ?? true)
            }
        } catch {
            throw .writeFailed
        }
    }
}
