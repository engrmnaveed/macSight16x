// SPDX-License-Identifier: Apache-2.0

import GRDB
import SQLite3

/// Deleting many rows that others may name, without SQLite looking for those row by row (store.md §15.11).
///
/// SQLite's own switch for that (`PRAGMA foreign_keys`) is a connection's, and holds until it is turned back. Were it
/// turned off on the store's writer, an error or a cancelled task could leave it off for every write that follows. So
/// it is never turned off there: the transaction has a connection of its own, which is closed at its end.
extension SightDatabase {
    /// Runs one write transaction in which no reference is checked, and closes the connection it ran on. The store's
    /// writer is held meanwhile, so nothing else writes, and the two never wait for each other's lock.
    ///
    /// Whoever calls it sees to the references: it deletes nothing that is named, or everything.
    ///
    /// A cancelled task does not cut it off. It ends whole, or leaves nothing. Once the database is closed it throws
    /// `StoreError.closed`: a connection of its own would make files again that may be deleted by then.
    func writeUnchecked<Value: Sendable>(
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws -> Value {
        // The pool was opened at the resolved path. A link in the original URL may now lead elsewhere.
        let path = pool.path
        return try await pool.writeWithoutTransaction { [self] writer in
            // Looked at with the writer held: `close()` marks first and then waits for the writer.
            guard !isClosed, let handle = writer.sqliteConnection else { throw StoreError.closed }
            // The resolved path itself may now name another file. Only an explicit no permits a second opening.
            var moved: CInt = -1
            let code = sqlite3_file_control(handle, "main", SQLITE_FCNTL_HAS_MOVED, &moved)
            guard code == SQLITE_OK, moved >= 0 else { throw DatabaseError(resultCode: .SQLITE_IOERR) }
            guard moved == 0 else { throw DatabaseError(resultCode: .SQLITE_READONLY_DBMOVED) }
            let queue = try DatabaseQueue(path: path, configuration: Self.configuration(checksReferences: false))
            defer { try? queue.close() }
            return try queue.write(work)
        }
    }
}
