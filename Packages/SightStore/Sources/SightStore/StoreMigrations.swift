// SPDX-License-Identifier: Apache-2.0

import GRDB

/// The database's migrations, in the order they run.
///
/// Each is named and its SQL is fixed text in `StoreSQL`. A released migration is never edited: a change to the schema
/// is a new migration at the end of the list. The database is never erased because its schema changed.
enum StoreMigrations {
    /// Every migration's name, oldest first.
    /// When a new migration alters a table, pin its SQL digest in `MigrationSchemaTests.swift` too.
    static let identifiers = ["metrics-1", "flows-1", "answers-1", "flows-2", "browsers-1", "flows-3", "metrics-2"]

    /// A migrator that knows every migration of this version.
    static func migrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("metrics-1") { connection in
            try connection.execute(sql: StoreSQL.metrics1)
        }
        migrator.registerMigration("flows-1") { connection in
            try connection.execute(sql: StoreSQL.flows1)
        }
        // It names no other table, so it has no reference of its own to check. By default the migrator would check
        // every one in the file, and an old row that names nothing would keep the whole history shut.
        migrator.registerMigration("answers-1", foreignKeyChecks: .immediate) { connection in
            try connection.execute(sql: StoreSQL.answers1)
        }
        // It adds columns that name no row, so there is nothing to check either.
        migrator.registerMigration("flows-2", foreignKeyChecks: .immediate) { connection in
            try connection.execute(sql: StoreSQL.flows2)
        }
        // Tables that name no other, as the answers'.
        migrator.registerMigration("browsers-1", foreignKeyChecks: .immediate) { connection in
            try connection.execute(sql: StoreSQL.browsers1)
        }
        // Columns again that name no row.
        migrator.registerMigration("flows-3", foreignKeyChecks: .immediate) { connection in
            try connection.execute(sql: StoreSQL.flows3)
        }
        // No table refers to metric_gap and it refers to none.
        migrator.registerMigration("metrics-2", foreignKeyChecks: .immediate) { connection in
            try connection.execute(sql: StoreSQL.metrics2)
        }
        return migrator
    }
}
