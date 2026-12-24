// SPDX-License-Identifier: Apache-2.0

import GRDB

/// How a test has a correction of store time fail.
enum Refusal: CaseIterable {
    /// Late in the move: the runs are the last to move.
    case move
    /// At the commit, when everything has been written.
    case commit

    private static let observer = NoCommit()

    func begin(on pool: DatabasePool) async throws {
        switch self {
        case .move:
            try await pool.write { connection in
                try connection.execute(sql: """
                CREATE TRIGGER fails BEFORE UPDATE OF started ON flow_run BEGIN SELECT RAISE(ABORT, 'made up'); END
                """)
            }
        case .commit:
            pool.add(transactionObserver: Self.observer, extent: .databaseLifetime)
        }
    }

    func end(on pool: DatabasePool) async throws {
        switch self {
        case .move: try await pool.write { try $0.execute(sql: "DROP TRIGGER fails") }
        case .commit: pool.remove(transactionObserver: Self.observer)
        }
    }

    /// Refuses every commit.
    private final class NoCommit: TransactionObserver, Sendable {
        func observes(eventsOfKind _: DatabaseEventKind) -> Bool {
            false
        }

        func databaseDidChange(with _: DatabaseEvent) {}

        func databaseWillCommit() throws {
            throw DatabaseError(resultCode: .SQLITE_FULL)
        }

        func databaseDidCommit(_: Database) {}

        func databaseDidRollback(_: Database) {}
    }
}
