// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

extension MigrationTests {
    /// Go directly to the migrator. At an ordinary open the check of the copy would refuse this file first.
    @Test func `a failed copy rolls back the new table and the migration mark with it`() async throws {
        let folder = try TemporaryFolder()
        let pool = try Self.pool(folder)
        defer { try? pool.close() }
        let migrator = StoreMigrations.migrator()
        try migrator.migrate(pool, upTo: "flows-3")
        try await pool.write { connection in
            try connection.execute(sql: """
            INSERT INTO metric_gap VALUES ('cpu', 1, 2, 'notRunning');
            PRAGMA ignore_check_constraints = ON;
            INSERT INTO metric_gap VALUES ('cpu', 4, 3, 'fellBehind');
            PRAGMA ignore_check_constraints = OFF;
            """)
        }
        let before = try await pool.read(Self.contents)
        #expect(throws: DatabaseError.self) { try migrator.migrate(pool) }
        #expect(try await pool.read(Self.contents) == before)
        let schema = try Self.snapshot(after: "flows-3")
        let actual = try await pool.read(Self.schema)
        #expect(actual.differences(from: schema) == [])
        let applied = try await pool.read { try migrator.appliedIdentifiers($0) }
        #expect(!applied.contains("metrics-2"))
    }

    @Test func `the migrator through flows-3 refuses metrics-2 without touching any file`() async throws {
        let folder = try TemporaryFolder()
        let url = folder.file("Sight.sqlite")
        let pool = try Self.pool(folder)
        defer { try? pool.close() }
        try StoreMigrations.migrator().migrate(pool)
        try await pool.write { try Self.sampleRows["metrics-2"]?.insert($0) }
        var previous = DatabaseMigrator()
        for name in StoreMigrations.identifiers.prefix(while: { $0 != "metrics-2" }) {
            previous.registerMigration(name) { _ in }
        }
        let older = previous
        let files = [url, folder.file("Sight.sqlite-wal"), folder.file("Sight.sqlite-shm")]
        let before = try files.map { try Data(contentsOf: $0) }
        await #expect(throws: StoreError.newerSchema) {
            try await SightDatabase.open(at: url, rebuild: SightDatabase.rebuild, migrator: older)
        }
        #expect(try files.map { try Data(contentsOf: $0) } == before)
    }
}
