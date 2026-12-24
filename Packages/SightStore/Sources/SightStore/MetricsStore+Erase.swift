// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore

/// Erasing vitals history from Settings (security-privacy §4).
public extension MetricsStore {
    /// Deletes every vitals row and where each job had reached, then rebuilds the file and empties the WAL, so the
    /// database file keeps nothing that was deleted. The pulls after it take only what the sampler reads from now on:
    /// its last hour is not brought back, and the row of the minute in progress is made of the rest of that minute.
    ///
    /// But where the clock is set back within the hour after the erase, gaps and readings from before it can come back,
    /// until the sampler's hour in memory is cleared too. So the app calls this through one door, which does that once
    /// this has answered (`VitalsWiring.erase(_:)` in `SightPresentation`, store.md §6).
    ///
    /// It throws only when nothing was erased. Once the rows are deleted it runs to its end though the caller is
    /// cancelled, and answers when the files are done with. Reads go on while the file is rebuilt, and find no vitals.
    ///
    /// The drive may still hold old blocks until it reuses them; on an SSD nothing a program does can promise they are
    /// gone. The disk's own encryption (FileVault) is what protects them.
    @discardableResult
    func eraseAll() async throws(StoreError) -> EraseResult {
        guard !database.isClosed else { throw .closed }
        let stored = try await loadedProgress()
        let now = clock.now()
        let step = try await stepClock(stored, now: now)
        var next = StoreProgress()
        next.clock = step.state
        next.pulledThrough = minuteStart(Date(timeIntervalSince1970: step.storeTime))
        let saved = next
        do {
            try await database.pool.write { [database, stepper, clock] connection in
                try connection.execute(sql: StoreSQL.eraseVitals)
                try database.time.save(saved, after: stored, by: stepper, reading: clock, in: connection)
                try SightDatabase.oweCompaction(connection, for: .cleared)
                database.debt.withLock { $0.owe(.cleared) }
            }
        } catch {
            Self.log.error("Erasing vitals history failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .writeFailed
        }
        startAfresh(from: saved)
        // The sampler still holds its last hour, and the minute in progress began before this.
        continuityFrom = max(continuityFrom ?? now.wall, now.wall)
        isCursorOfThisRun = true
        // Only this takes them out of the files, so it is no part of the caller's task.
        switch await Task(operation: { [database] in await database.compact(by: SightDatabase.rebuild) }).value {
        case .done: return .erased
        // One that something else had asked for came first, and took these out too.
        case .notOwed: return .erased
        // These are out. What is still owed is for something that was cleared since.
        case .owed: return .erased
        case .failed: return .oldPagesMayRemain
        }
    }
}
