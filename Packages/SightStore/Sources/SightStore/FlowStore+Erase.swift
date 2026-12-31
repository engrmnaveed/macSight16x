// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// Erasing the connection history from Settings (security-privacy §4).
public extension FlowStore {
    /// Deletes every connection, everything they name, every roll-up, and when Sight was looking, in one transaction,
    /// and rebuilds the files so that they keep none of it. The time of the erase is store time
    /// (`SightDatabase.storeTime`). Vitals history is `MetricsStore`'s to erase.
    ///
    /// It throws only when nothing was erased. The result says whether the files were rebuilt: where they could not
    /// be, the tables are empty all the same, the pages that held the rows stay in the file until they are, and that
    /// stays owed (`compaction`). A drive may keep old blocks until it reuses them (store.md §6).
    ///
    /// The run that was being written is gone with the rest, so the pipeline must be the one that calls it
    /// (`FlowPipeline.erase(by:)`): it holds what arrives meanwhile, and opens a new run.
    @discardableResult
    func eraseActivity(at time: Date) async throws(FlowSinkError) -> FlowCompaction {
        guard !database.isClosed else { throw .notOpen }
        do {
            try await database.writeUnchecked { [self] connection in
                try Self.eraseConnections(in: connection, at: time.stored)
                database.debt.withLock { $0.owe(.cleared) }
                database.farEnds.withLock { $0.memory.history = ContactHistory() }
            }
        } catch {
            throw Self.sinkError(error, "erase the connection history")
        }
        jobs.erased()
        database.farEnds.withLock { $0.foundNoPrograms() }
        danglingReferences = 0
        // One that a revision had asked for may have come first, and cleared what this left too.
        let outcome = await compact()
        return outcome == .notOwed ? .done : outcome
    }

    internal static func eraseConnections(in connection: Database, at time: Double) throws {
        try connection.execute(sql: StoreSQL.eraseFlows)
        try connection.execute(sql: StoreSQL.eraseMarks, arguments: ["time": time])
        guard connection.changesCount == 1 else { throw RecordDeletionError.other }
        try SightDatabase.oweCompaction(connection, for: .cleared)
    }
}
