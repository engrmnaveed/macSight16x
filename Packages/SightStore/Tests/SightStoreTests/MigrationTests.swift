// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

struct MigrationTests {
    /// Rows a database at one version holds, inserted right after that version's migration: statements, and rows of
    /// the flow tables' fixtures.
    struct SampleRows: Sendable {
        var statements: [String] = []
        var rows: [TableRow] = []

        /// How many rows they add: each statement that inserts adds one, and each fixture row.
        var count: Int {
            statements.count { $0.hasPrefix("INSERT") } + rows.count
        }

        func insert(_ connection: Database) throws {
            for statement in statements {
                try connection.execute(sql: statement)
            }
            for row in rows {
                try FlowRows.write(row.table, row.columns, in: connection)
            }
        }
    }

    /// Rows a database at each version holds, inserted right after that version's migration. Each later migration
    /// must keep them unchanged. Add an entry with every new migration. The mark of `answers-1` has none here: the next
    /// opening pays what it stands for and takes it away (`ProgramAnswerDebtTests`).
    static let sampleRows: [String: SampleRows] = [
        "metrics-1": SampleRows(statements: [
            """
            INSERT INTO metric_series (id, source, name, instance_kind, instance_index, instance_text, \
            instance_truncated) VALUES (1, 'network', 'network.received', 2, 0, 'made-up; DROP TABLE x', 0)
            """,
            "INSERT INTO metric_1m_recent VALUES (1796342400, 1, 1.5, 1, 2, 2, 2, 1)",
            "INSERT INTO metric_1m VALUES (1, 1796342340, NULL, NULL, NULL, NULL, 0, 0)",
            "INSERT INTO metric_15m VALUES (1, 1796341500, 3, 1, 5, 4, 10, 2, 3)",
            "INSERT INTO metric_1h VALUES (1, 1796338800, 3, 1, 5, 4, 40, 2, 3)",
            "INSERT INTO metric_gap VALUES ('network', 1796342400.5, 1796342405, 'sourceFailed')",
            "INSERT INTO metric_gap VALUES ('network', 1796342400.5, 1796371200, 'notRunning')",
            "INSERT INTO metric_gap VALUES ('network', 1796342400.5, 1796371201, 'fellBehind')",
            "INSERT INTO metric_gap VALUES ('cpu', 1796342400.5, 1796342400.5, 'switchedOff')",
            "UPDATE metric_progress SET pulled_through = 1796342400, clock_last_store_time = 1796342410.5 WHERE id = 1",
        ]),
        "flows-1": SampleRows(rows: FlowRows.graph),
        "answers-1": SampleRows(statements: [
            "INSERT INTO program_answer VALUES ('EXAMPLETM1', 'com.example.helper', 1, 1796342400.5, '1')",
            "INSERT INTO program_answer VALUES ('EXAMPLETM2', 'com.example.helper', 0, 1796342401, '2027.1')",
        ]),
        "flows-2": SampleRows(rows: [TableRow(table: "session", columns: FlowRows.fresh("session"))]),
        "browsers-1": SampleRows(statements: [
            """
            INSERT INTO persons_browser VALUES (1, '/Applications/Example Web.app', 'EXAMPLETM1', 'com.example.web', \
            'Example Web', 'Example Web', 0, 1796342400.5)
            """,
            """
            INSERT INTO persons_browser VALUES (2, '/Applications/Example Old.app', NULL, NULL, NULL, \
            'made-up; DROP TABLE x', 1, 1796342401)
            """,
            "INSERT INTO own_browsers_used VALUES (1, 1)",
        ]),
        "flows-3": SampleRows(rows: [TableRow(table: "process", columns: FlowRows.processSignedByNobody)]),
        "metrics-2": SampleRows(statements: [
            "INSERT INTO metric_gap VALUES ('network', 1796342400.5, 1796342405, 'future')",
        ]),
    ]

    /// The rows each migration makes itself: `metrics-1` its progress row; `flows-1` its progress row and the one
    /// destination not kept, id 1; the others none.
    static let rowsMade = [
        "metrics-1": 1, "flows-1": 2, "answers-1": 0, "flows-2": 0, "browsers-1": 0, "flows-3": 0,
        "metrics-2": 0,
    ]

    static func pool(_ folder: TemporaryFolder) throws -> DatabasePool {
        try DatabasePool(path: folder.file("Sight.sqlite").path(percentEncoded: false))
    }

    /// Every row of every table but the migrator's own, as stored, by table.
    static func contents(_ connection: Database) throws -> [String: [[DatabaseValue]]] {
        let tables = try String.fetchAll(connection, sql: """
        SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
        """)
        var contents: [String: [[DatabaseValue]]] = [:]
        for table in tables {
            let rows = try Row.fetchAll(connection, sql: "SELECT * FROM " + table)
            contents[table] = rows.map { Array($0.databaseValues) }
        }
        return contents
    }

    /// The schema as `sqlite_schema` holds it, in a fixed order: what the snapshots pin.
    static func schema(_ connection: Database) throws -> String {
        try String.fetchAll(connection, sql: """
        SELECT sql FROM sqlite_schema
        WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
        ORDER BY type, name
        """).joined(separator: ";\n\n") + ";\n"
    }

    static func snapshot(after identifier: String) throws -> String {
        let name = "schema-after-\(identifier).sql"
        let url = try #require(Bundle.module.url(forResource: "Fixtures/" + name, withExtension: nil))
        return try String(contentsOf: url, encoding: .utf8)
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
        #expect(state.secureDelete == 1, "what is deleted is overwritten")
    }

    @Test func `the migrations are these, in this order`() {
        #expect(StoreMigrations.identifiers == [
            "metrics-1", "flows-1", "answers-1", "flows-2", "browsers-1", "flows-3", "metrics-2",
        ])
        #expect(StoreMigrations.migrator().migrations == StoreMigrations.identifiers)
    }

    /// What makes an older version leave the file alone (`SightDatabase.open(at:)`): it finds a migration it does not
    /// know.
    @Test func `a version that lacks the last migrations knows that the file is newer than it is`() async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        defer { try? pool.close() }
        try StoreMigrations.migrator().migrate(pool)
        for known in 0 ... StoreMigrations.identifiers.count {
            var older = DatabaseMigrator()
            for identifier in StoreMigrations.identifiers.prefix(known) {
                older.registerMigration(identifier) { _ in }
            }
            let migrator = older
            let isNewer = try await pool.read { try migrator.hasBeenSuperseded($0) }
            #expect(isNewer == (known < StoreMigrations.identifiers.count), "it knows \(known)")
        }
    }

    @Test func `every sample row has an entry for every migration`() {
        #expect(Set(Self.sampleRows.keys) == Set(StoreMigrations.identifiers))
    }

    @Test(arguments: StoreMigrations.identifiers)
    func `a database at an earlier version keeps its rows unchanged when migrated to the latest`(
        version: String
    ) async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        let migrator = StoreMigrations.migrator()
        var inserted = 0
        var made = 0
        for identifier in StoreMigrations.identifiers {
            try migrator.migrate(pool, upTo: identifier)
            let rows = Self.sampleRows[identifier] ?? SampleRows()
            try await pool.write { try rows.insert($0) }
            inserted += rows.count
            made += Self.rowsMade[identifier] ?? 0
            if identifier == version {
                break
            }
        }
        let before = try await pool.read(Self.contents)
        try pool.close()

        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let (after, state) = try await database.pool.read { connection in
            try (Self.contents(connection), State(connection))
        }
        let total = { (contents: [String: [[DatabaseValue]]]) in contents.values.map(\.count).reduce(0, +) }
        #expect(total(before) == inserted + made)
        #expect(total(after) == inserted + Self.rowsMade.values.reduce(0, +))
        #expect(after["metric_gap"] == before["metric_gap"])
        let fresh = try TemporaryFolder()
        let empty = try await SightDatabase.open(at: fresh.file("Sight.sqlite"))
        defer { empty.close() }
        let schema = try await empty.pool.read(Self.schema)
        #expect(try await database.pool.read(Self.schema) == schema)
        for (table, rows) in before {
            // A later migration may add columns, at a row's end.
            let kept = zip(after[table] ?? [], rows).map { Array($0.prefix($1.count)) }
            #expect(kept == rows, "\(table)")
        }
        #expect(state.applied == Set(StoreMigrations.identifiers))
        #expect(state.integrity == ["ok"])
        #expect(state.foreignKeyProblems == 0)
    }

    /// Nothing is stood in for what no one wrote down: the session's program was never known.
    @Test func `a session from before flows-2 says that nothing was reported of its program`() async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        try StoreMigrations.migrator().migrate(pool, upTo: "answers-1")
        try await pool.write { try FlowRows.insertGraph(in: $0) }
        try pool.close()

        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let store = FlowStore(database: database)
        let sessions = try await store.sessions(during: .distantPast ..< .distantFuture, limit: 10).sessions
        #expect(sessions.map(\.session.rootProgram) == sessions.map { .notKnown($0.session.root) })
        #expect(sessions.count == 1)
    }

    /// A migration that adds a table must not be stopped by an old row elsewhere: the whole history would stay shut for
    /// it. The row stays as it was, for the job that deals with such rows.
    @Test func `an old row that names nothing keeps neither the file shut nor the answers unread`() async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        try StoreMigrations.migrator().migrate(pool, upTo: "flows-1")
        try await pool.write { try FlowRows.insertGraph(in: $0) }
        try await pool.writeWithoutTransaction { connection in
            try connection.execute(sql: """
            PRAGMA foreign_keys = OFF; UPDATE flow SET session = 999; PRAGMA foreign_keys = ON
            """)
        }
        let before = try await pool.read { try (State($0).foreignKeyProblems, Self.contents($0)) }
        #expect(before.0 > 0, "a session no row has")
        try pool.close()

        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let store = try #require(ProgramAnswerStore(database: database, build: "1"))
        #expect(try await store.answers() == [:])
        try await store.keep(.agent, for: AnswerFixture.program(1))
        #expect(try await store.answers() == [AnswerFixture.program(1): .agent])
        let after = try await database.pool.read { try (State($0), Self.contents($0)) }
        #expect(after.0.foreignKeyProblems == before.0)
        #expect(after.0.foreignKeys == 1, "a new row is still held to what it names")
        #expect(after.1["flow"] == before.1["flow"])
    }

    /// The schema after the last migration, as committed. It fails if a released migration is edited: change the
    /// schema with a new migration and a new snapshot instead.
    @Test func `the schema matches the committed snapshot`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
        defer { database.close() }
        let schema = try await database.pool.read(Self.schema)
        let name = try #require(StoreMigrations.identifiers.last)
        #expect(try schema == Self.snapshot(after: name), "Snapshot after \(name) differs. Actual schema:\n\(schema)")
    }

    /// The schema after each migration, as committed: a released migration's SQL stays pinned once later ones exist.
    @Test(arguments: StoreMigrations.identifiers)
    func `the schema after each migration matches its committed snapshot`(identifier: String) async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        defer { try? pool.close() }
        try StoreMigrations.migrator().migrate(pool, upTo: identifier)
        let schema = try await pool.read(Self.schema)
        #expect(
            try schema == Self.snapshot(after: identifier),
            "Snapshot after \(identifier) differs. Actual schema:\n\(schema)"
        )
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
        let secureDelete: Int?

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
            secureDelete = try Int.fetchOne(connection, sql: "PRAGMA secure_delete")
        }
    }
}
