// SPDX-License-Identifier: Apache-2.0

import GRDB
import SQLite3

/// How much the store's writer did, counted in the steps of SQLite's own programs: a row looked at, a comparison, a
/// column read. They are the same under any load, which time is not, and for one version of SQLite: another macOS may
/// count differently, or choose another plan. Where a test of these fails on a new one, look at the plan first.
enum WriterSteps {
    /// Does some work and gives the steps the writer's statements took meanwhile, those of triggers included. It counts
    /// the statements that are kept for use again, as every one the store runs is.
    static func taken(by pool: DatabasePool, during work: () async throws -> Void) async throws -> Int {
        _ = try await take(from: pool)
        try await work()
        return try await take(from: pool)
    }

    /// The steps since the last call.
    private static func take(from pool: DatabasePool) async throws -> Int {
        try await pool.writeWithoutTransaction { connection in
            var steps = 0
            var statement = sqlite3_next_stmt(connection.sqliteConnection, nil)
            while let current = statement {
                steps += Int(sqlite3_stmt_status(current, SQLITE_STMTSTATUS_VM_STEP, 1))
                statement = sqlite3_next_stmt(connection.sqliteConnection, current)
            }
            return steps
        }
    }
}
