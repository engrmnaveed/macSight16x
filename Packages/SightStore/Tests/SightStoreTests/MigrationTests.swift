// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

struct MigrationTests {
    /// Rows a database at each version holds, inserted right after that version's migration. Each later migration
    /// must keep them. Add an entry with every new migration.
    static let sampleRows: [String: [String]] = [
        "metrics-1": [
            """
            INSERT INTO metric_series (id, source, name, instance_kind, instance_index, instance_text, \
            instance_truncated) VALUES (1, 'network', 'network.received', 2, 0, 'made-up; DROP TABLE x', 0)
            """,
            "INSERT INTO metric_1m_recent VALUES (1796342400, 1, 1.5, 1, 2, 2, 2, 1)",
            "INSERT INTO metric_1m VALUES (1, 1796342340, NULL, NULL, NULL, NULL, 0, 0)",
            "INSERT INTO metric_15m VALUES (1, 1796341500, 3, 1, 5, 4, 10, 2, 3)",
            "INSERT INTO metric_1h VALUES (1, 1796338800, 3, 1, 5, 4, 40, 2, 3)",
            "INSERT INTO metric_gap VALUES ('network', 1796342400.5, 1796342405, 'sourceFailed')",
        ],
    ]

    static func pool(_ folder: TemporaryFolder) throws -> DatabasePool {
        try DatabasePool(path: folder.file("Sight.sqlite").path(percentEncoded: false))
    }

    static func rowCounts(_ connection: Database) throws -> [Int] {
        try ["metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap"].map {
            try Int.fetchOne(connection, sql: "SELECT count(*) FROM " + $0) ?? 0
        }
    }

    @Test func `an empty database is brought to the latest version, consistent`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let state = try await database.pool.read { connection in
            try State(connection)
        }
        #expect(state.integrity == ["ok"])
        #expect(state.foreignKeyProblems == 0)
        #expect(state.applied == Set(StoreMigrations.identifiers))
        #expect(state.journalMode == "wal")
        #expect(state.synchronous == 2)
        #expect(state.foreignKeys == 1)
        #expect(state.tempStore == 2)
        #expect(state.fullFsync == 0, "commits are synced with fsync")
        #expect(state.checkpointFullFsync == 1, "checkpoints flush the drive's cache")
    }

    @Test func `every sample row has an entry for every migration`() {
        #expect(Set(Self.sampleRows.keys) == Set(StoreMigrations.identifiers))
    }

    @Test(arguments: StoreMigrations.identifiers)
    func `a database at an earlier version keeps its rows when migrated to the latest`(version: String) async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        let migrator = StoreMigrations.migrator()
        var inserted = 0
        for identifier in StoreMigrations.identifiers {
            try migrator.migrate(pool, upTo: identifier)
            inserted += try await pool.write { connection in
                let statements = Self.sampleRows[identifier] ?? []
                for statement in statements {
                    try connection.execute(sql: statement)
                }
                return statements.count
            }
            if identifier == version {
                break
            }
        }
        let before = try await pool.read(Self.rowCounts)
        try pool.close()

        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let (after, state) = try await database.pool.read { connection in
            try (Self.rowCounts(connection), State(connection))
        }
        #expect(after == before)
        #expect(after.reduce(0, +) == inserted)
        #expect(state.integrity == ["ok"])
        #expect(state.foreignKeyProblems == 0)
    }

    /// The schema after the last migration, as committed. It fails if a released migration is edited: change the
    /// schema with a new migration and a new snapshot instead.
    @Test func `the schema matches the committed snapshot`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let schema = try await database.pool.read { connection in
            try String.fetchAll(connection, sql: """
            SELECT sql FROM sqlite_schema
            WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
            ORDER BY type, name
            """).joined(separator: ";\n\n") + ";\n"
        }
        let name = try "schema-after-\(#require(StoreMigrations.identifiers.last)).sql"
        let url = try #require(Bundle.module.url(forResource: "Fixtures/" + name, withExtension: nil))
        let committed = try String(contentsOf: url, encoding: .utf8)
        #expect(schema == committed, "Snapshot \(name) differs. Actual schema:\n\(schema)")
    }

    /// What a database says about itself.
    struct State {
        let integrity: [String]
        let foreignKeyProblems: Int
        let applied: Set<String>
        let journalMode: String?
        let synchronous: Int?
        let foreignKeys: Int?
        let tempStore: Int?
        let fullFsync: Int?
        let checkpointFullFsync: Int?

        init(_ connection: Database) throws {
            integrity = try String.fetchAll(connection, sql: "PRAGMA integrity_check")
            foreignKeyProblems = try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
            applied = try StoreMigrations.migrator().appliedIdentifiers(connection)
            journalMode = try String.fetchOne(connection, sql: "PRAGMA journal_mode")
            synchronous = try Int.fetchOne(connection, sql: "PRAGMA synchronous")
            foreignKeys = try Int.fetchOne(connection, sql: "PRAGMA foreign_keys")
            tempStore = try Int.fetchOne(connection, sql: "PRAGMA temp_store")
            fullFsync = try Int.fetchOne(connection, sql: "PRAGMA fullfsync")
            checkpointFullFsync = try Int.fetchOne(connection, sql: "PRAGMA checkpoint_fullfsync")
        }
    }
}
