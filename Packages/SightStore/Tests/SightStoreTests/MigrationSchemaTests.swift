// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import GRDB
@testable import SightStore
import Testing

extension MigrationTests {
    /// The same comparisons as "Delete everything" (store.md §6). SQLite may change how it spells a table
    /// after ALTER TABLE. The text of untouched definitions, including index predicates, still counts.
    struct Schema: Equatable, Sendable {
        let definitions: [[DatabaseValue]]
        let columns: [[DatabaseValue]]
        let indexes: [[DatabaseValue]]
        let references: [[DatabaseValue]]

        /// Compare the original bytes. Decode the names and SQL only for the rows that differ.
        func differences(from expected: Schema) -> [String] {
            var changes: [String] = []
            func compare(_ part: String, _ actual: [[DatabaseValue]], _ wanted: [[DatabaseValue]]) {
                guard actual != wanted else { return }
                for change in actual.difference(from: wanted) {
                    let label: String
                    let row: [DatabaseValue]
                    switch change {
                    case let .remove(index, values, _): (label, row) = ("expected at \(index)", values)
                    case let .insert(index, values, _): (label, row) = ("found at \(index)", values)
                    }
                    let text = row.map { value in
                        if case let .blob(bytes) = value.storage, let string = String(data: bytes, encoding: .utf8) {
                            return string
                        }
                        return String(describing: value)
                    }
                    changes.append("\(part) \(label) \(text)")
                }
            }
            compare("definitions", definitions, expected.definitions)
            compare("columns", columns, expected.columns)
            compare("indexes", indexes, expected.indexes)
            compare("references", references, expected.references)
            return changes
        }
    }

    static func schema(_ connection: Database) throws -> Schema {
        func rows(_ sql: String) throws -> [[DatabaseValue]] {
            try Row.fetchAll(connection, sql: sql).map { Array($0.databaseValues) }
        }
        return try Schema(
            definitions: rows(StoreSQL.eraseSchema), columns: rows(StoreSQL.eraseColumns),
            indexes: rows(StoreSQL.eraseIndexes), references: rows(StoreSQL.eraseReferences)
        )
    }

    /// The snapshots list indexes before tables. Run the tables first and let the migrator supply its own
    /// bookkeeping table, which isn't part of the fixture.
    static func snapshot(after identifier: String) throws -> Schema {
        let name = "schema-after-\(identifier).sql"
        let url = try #require(Bundle.module.url(forResource: "Fixtures/" + name, withExtension: nil))
        let sql = try String(contentsOf: url, encoding: .utf8)
        let tables = try #require(sql.range(of: "CREATE TABLE ")).lowerBound
        var migrator = DatabaseMigrator()
        migrator.registerMigration(identifier) { connection in
            try connection.execute(sql: String(sql[tables...]))
            if tables != sql.startIndex {
                try connection.execute(sql: String(sql[..<tables]))
            }
        }
        let database = try DatabaseQueue()
        try migrator.migrate(database)
        return try database.read(schema)
    }

    /// Column and key information cannot reveal a changed CHECK. Pin the SQL Sight gives SQLite for every
    /// migration that creates or alters session, process or metric_gap, before SQLite rewrites it.
    @Test func `the migrations of the three altered tables keep their original SQL`() {
        func digest(_ sql: String) -> String {
            SHA256.hash(data: Data(sql.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        #expect(digest(StoreSQL.metrics1) == "28b37cb25a2ad65aaca2d9e083a427b2230037f58bc1a817f38b5fac70e422c7")
        #expect(digest(StoreSQL.flows1) == "28595fd25732ea70fd20513e2e173d6f23fece6ce91c7f3ae75afa5679beb26f")
        #expect(digest(StoreSQL.flows2) == "5607a463941df1cf90cf86af7b0d96ba947f2507039da077b486466563792a35")
        #expect(digest(StoreSQL.flows3) == "34a1e92406330932a82ab6073a16d44fc1db59e9ac88c022f6ccf62f837f8edd")
        #expect(digest(StoreSQL.metrics2) == "19758a021492fb1e01088efbbb24efa264062471fdd745dd47fda8c7e0e780cb")
    }

    @Test func `another spelling of all three altered tables matches the snapshot`() throws {
        let database = try DatabaseQueue()
        try StoreMigrations.migrator().migrate(database)
        try database.write { connection in
            let before = try String.fetchAll(connection, sql: StoreSQL.alteredDefinitions)
            try connection.execute(sql: StoreSQL.otherSpelling)
            let after = try String.fetchAll(connection, sql: StoreSQL.alteredDefinitions)
            try #require(before.count == 3 && after.count == 3)
            try #require(zip(before, after).allSatisfy { $0 != $1 })
        }
        let name = try #require(StoreMigrations.identifiers.last)
        let actual = try database.read(Self.schema)
        #expect(try actual.differences(from: Self.snapshot(after: name)) == [])
    }

    @Test(arguments: [
        StoreSQL.extraGeneratedColumn, StoreSQL.otherType, StoreSQL.otherDefault, StoreSQL.otherKey,
        StoreSQL.missingSessionReference, StoreSQL.descendingKey, StoreSQL.otherPredicate,
        """
        DROP TABLE program_answer_debt;
        CREATE TABLE program_answer_debt (
          id INTEGER PRIMARY KEY CONSTRAINT answer_debt_one CHECK (id = 2)
        ) STRICT;
        """,
    ])
    func `a change to the schema differs from the snapshot`(sql: String) throws {
        let database = try DatabaseQueue()
        try StoreMigrations.migrator().migrate(database)
        let name = try #require(StoreMigrations.identifiers.last)
        let expected = try Self.snapshot(after: name)
        try #require(try database.read(Self.schema).differences(from: expected) == [])
        try database.write { try $0.execute(sql: sql) }
        let actual = try database.read(Self.schema)
        #expect(actual != expected)
        #expect(!actual.differences(from: expected).isEmpty)
    }
}
