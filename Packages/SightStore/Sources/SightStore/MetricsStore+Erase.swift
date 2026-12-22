// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore

/// Erasing vitals history from Settings (security-privacy §4).
public extension MetricsStore {
    /// Deletes every vitals row and where each job had reached, then rebuilds the file and empties the WAL, so the
    /// database file keeps nothing that was deleted. The next pull takes only minutes that close after now: the
    /// sampler's last hour is not brought back.
    ///
    /// The drive may still hold old blocks until it reuses them; on an SSD nothing a program does can promise they are
    /// gone. The disk's own encryption (FileVault) is what protects them.
    @discardableResult
    func eraseAll() async throws(StoreError) -> EraseResult {
        guard !database.isClosed else { throw .closed }
        let step = try await stepClock(loadedProgress(), now: clock.now())
        var next = StoreProgress()
        next.clock = step.state
        next.pulledThrough = minuteStart(Date(timeIntervalSince1970: step.storeTime))
        let saved = next
        let emptied: Bool
        do {
            try await database.pool.write { connection in
                try connection.execute(sql: StoreSQL.eraseVitals)
                try saved.save(connection)
            }
            emptied = try await database.pool.barrierWriteWithoutTransaction { connection in
                try connection.execute(sql: StoreSQL.vacuum)
                return try SightDatabase.truncateWAL(connection)
            }
        } catch {
            Self.log.error("Erasing vitals history failed (code \(SightDatabase.resultCode(error), privacy: .public))")
            throw .writeFailed
        }
        progress = saved
        memory = IntakeMemory()
        previousReading = nil
        seriesIDs = [:]
        return emptied ? .erased : .oldPagesMayRemain
    }
}
