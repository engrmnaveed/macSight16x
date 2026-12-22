// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore
import SightFlows

/// Leaving nothing behind: rebuilding the database's files without what was deleted, and the mark that says it is owed
/// (store.md §15.8).
///
/// The mark is the number SQLite keeps in the file's header for the application (`PRAGMA user_version`). Nothing else
/// uses it: the migrator keeps a table of its own. It is written like a row, so it is there exactly when what it stands
/// for is, and it survives a crash.
extension SightDatabase {
    /// Rebuilds the files, and says whether the WAL could be emptied. The store's own is `rebuild(_:)`.
    typealias Rebuild = @Sendable (Database) throws -> Bool

    // MARK: - The mark

    /// Marks a compaction as owed, inside the transaction that cleared what the files may still hold a copy of.
    static func oweCompaction(_ connection: Database) throws {
        try connection.execute(sql: StoreSQL.compactionOwed)
    }

    /// Whether a compaction is marked as owed.
    static func owesCompaction(_ connection: Database) throws -> Bool {
        try Int.fetchOne(connection, sql: StoreSQL.compactionMark) != 0
    }

    // MARK: - Compacting

    /// Rebuilds the files and takes the mark back, once neither file holds an old page. A crash between the two leaves
    /// the mark, and one compaction too many. It runs where `rebuild(_:)` may.
    static func compact(_ connection: Database, by rebuild: Rebuild) throws -> FlowCompaction {
        guard try rebuild(connection) else { return .failed(.busy) }
        try connection.execute(sql: StoreSQL.compactionDone)
        return .done
    }

    /// Runs a compaction that was still owed when Sight last stopped, before anything else has the database. One that
    /// cannot run leaves the mark, and does not keep the database from being used.
    static func compactAtStart(_ pool: DatabasePool, by rebuild: @escaping Rebuild) async -> FlowCompaction {
        do {
            return try await pool.barrierWriteWithoutTransaction { connection in
                guard try owesCompaction(connection) else { return .notOwed }
                return try compact(connection, by: rebuild)
            }
        } catch {
            log.error("Could not compact at the start (code \(resultCode(error), privacy: .public))")
            return .failed(compactionFailure(error))
        }
    }

    /// Rebuilds the file from the rows it holds, and empties the WAL, so that neither keeps a copy of anything deleted.
    /// It runs on the writer's connection with no read of this database in progress (`barrierWriteWithoutTransaction`).
    ///
    /// The copy it is made from is as large as the database. It goes to a temporary file, not to memory as the store's
    /// sorts do, and few of its pages are held at a time (`StoreSQL.rebuildPragmas`). Where there is no room for it,
    /// this throws, and the WAL is emptied all the same. Returns whether the WAL could be emptied; until it is, the
    /// file still has its old pages.
    static func rebuild(_ connection: Database) throws -> Bool {
        do {
            defer { try? connection.execute(sql: StoreSQL.usualPragmas) }
            try connection.execute(sql: StoreSQL.rebuildPragmas)
            try connection.execute(sql: StoreSQL.vacuum)
        } catch {
            _ = try? truncateWAL(connection)
            throw error
        }
        return try truncateWAL(connection)
    }

    /// Copies the WAL into the database and empties it, on the writer's connection with no read of this database in
    /// progress (`barrierWriteWithoutTransaction`). Another process holding the file open can still keep it from
    /// completing; it is tried twice. Returns whether it completed.
    static func truncateWAL(_ connection: Database) throws -> Bool {
        try connection.execute(sql: StoreSQL.shortBusyWait)
        defer { try? connection.execute(sql: StoreSQL.usualBusyWait) }
        for _ in 0 ..< 2 {
            let row = try Row.fetchOne(connection, sql: StoreSQL.checkpointTruncate)
            let busy: Int = row?[0] ?? 1
            if busy == 0 {
                return true
            }
        }
        return false
    }

    /// What a failed compaction means to the caller.
    static func compactionFailure(_ error: any Error) -> FlowCompactionFailure {
        switch ResultCode(rawValue: resultCode(error)) {
        case .SQLITE_FULL: .noRoom
        case .SQLITE_BUSY, .SQLITE_LOCKED: .busy
        default: .other
        }
    }
}
