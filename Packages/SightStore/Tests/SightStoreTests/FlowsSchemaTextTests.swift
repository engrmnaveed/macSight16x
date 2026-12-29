// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// Observed text and bytes in the flow tables, and what the schema asks of the system's SQLite (store.md §15).
struct FlowsSchemaTextTests {
    /// Made-up hostile text: quotes, a semicolon and SQL keywords, marks that reorder text, two spellings of one
    /// letter that differ in bytes, and more than 4 KiB.
    static let hostile = [
        "it's \"quoted\" `back` \\ slash %_*?",
        "x'); DROP TABLE flow; --",
        "SELECT * FROM actor WHERE 1 = 1 UNION SELECT sql FROM sqlite_schema",
        "\u{202E}gnp.exe \u{200F}\u{2066}isolated\u{2069}",
        "e\u{301} and \u{E9}",
        String(repeating: "N\u{E4}me \u{1F642} ';", count: 500),
    ]

    /// Sixteen bytes no text decoder would accept as they are.
    static let hostileBytes = Data([
        0x27, 0x3B, 0x22, 0x00, 0xFF, 0x2D, 0x2D, 0x0A, 0xE2, 0x80, 0xAE, 0x5C, 0x25, 0x5F, 0x2A, 0xC0,
    ])

    /// A column that holds observed or made-up text, and what else its row needs for the text to stand.
    struct TextColumn: Sendable, Hashable {
        let table: String
        let column: String
        var companions: Columns = [:]
    }

    static let textColumns = [
        TextColumn(table: "actor", column: "name"),
        TextColumn(table: "session", column: "agent_key"),
        TextColumn(table: "session", column: "project_path"),
        TextColumn(table: "session", column: "host_name"),
        TextColumn(table: "session", column: "root_path"),
        TextColumn(table: "session", column: "root_signing_id"),
        TextColumn(table: "session", column: "root_team_id"),
        TextColumn(table: "process", column: "path"),
        TextColumn(table: "process", column: "name"),
        TextColumn(table: "process", column: "signing_id"),
        TextColumn(table: "process", column: "team_id"),
        TextColumn(table: "flow", column: "host", companions: FlowCheckCases.knownHost),
    ]

    /// A column that holds bytes, and how a hostile value is made to fit it.
    struct BlobColumn: Sendable {
        let table: String
        let column: String
        let value: @Sendable (Data) -> Data
    }

    static let blobColumns = [
        BlobColumn(table: "actor", column: "uuid") { _ in hostileBytes },
        BlobColumn(table: "actor", column: "key") { $0 },
        BlobColumn(table: "session", column: "uuid") { _ in hostileBytes },
        BlobColumn(table: "session", column: "project_uuid") { _ in hostileBytes },
        BlobColumn(table: "destination", column: "key") { Data([3]) + $0 },
        BlobColumn(table: "flow", column: "connection") { _ in hostileBytes },
        BlobColumn(table: "flow", column: "local_address") { _ in hostileBytes.prefix(4) },
        BlobColumn(table: "flow", column: "remote_address") { _ in hostileBytes },
    ]

    /// The one text column that holds no observed text: a knowledge base's service key, whose CHECK refuses anything
    /// but its alphabet.
    static let serviceKey = "flow_hour.service_key"

    /// How the fresh row of a table stored a column: its storage class and its bytes.
    static func readBack(_ table: String, _ column: String, _ connection: Database) throws -> (String?, Data?) {
        let row = try Row.fetchOne(
            connection,
            sql: "SELECT typeof(\(column)) AS type, CAST(\(column) AS BLOB) AS bytes FROM \(table) WHERE id = 10"
        )
        return (row?["type"], row?["bytes"])
    }

    @Test func `hostile text bound into every text column round-trips byte for byte`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for text in Self.hostile {
                for target in Self.textColumns {
                    let row = FlowRows.fresh(target.table, target.companions.merging([
                        target.column: text.databaseValue,
                    ]) { $1 })
                    try FlowRows.tryAlone(in: connection) {
                        try FlowRows.write(target.table, row, in: connection)
                        let (type, stored) = try Self.readBack(target.table, target.column, connection)
                        #expect(type == "text", "\(target.table).\(target.column)")
                        #expect(stored == Data(text.utf8), "\(target.table).\(target.column)")
                    }
                }
                let key = FlowRows.fresh("flow_hour", ["service_key": text.databaseValue])
                let refusal = FlowsDatabase.refusal { try FlowRows.write("flow_hour", key, in: connection) }
                #expect(refusal?.message == "CHECK constraint failed: service_key_shape")
            }
        }
    }

    @Test func `hostile bytes bound into every byte column round-trip unchanged`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for text in Self.hostile {
                let bytes = Data(text.utf8) + Self.hostileBytes
                for target in Self.blobColumns {
                    let value = target.value(bytes)
                    let row = FlowRows.fresh(target.table, [target.column: value.databaseValue])
                    try FlowRows.tryAlone(in: connection) {
                        try FlowRows.write(target.table, row, in: connection)
                        let (type, stored) = try Self.readBack(target.table, target.column, connection)
                        #expect(type == "blob", "\(target.table).\(target.column)")
                        #expect(stored == value, "\(target.table).\(target.column)")
                    }
                }
            }
        }
    }

    @Test func `every text and byte column of the flow tables is in the round trip`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let declared = try await fixture.pool.read { connection in
            var declared: Set<String> = []
            for table in FlowRows.tables {
                let names = try String.fetchAll(
                    connection,
                    sql: "SELECT name FROM pragma_table_info(?) WHERE type IN ('TEXT', 'BLOB')",
                    arguments: [table]
                )
                declared.formUnion(names.map { table + "." + $0 })
            }
            return declared
        }
        let covered = Set(Self.textColumns.map { $0.table + "." + $0.column })
            .union(Self.blobColumns.map { $0.table + "." + $0.column })
            .union([Self.serviceKey])
        #expect(declared == covered)
    }

    /// What the schema uses that not every SQLite has, and the version that brought it: partial indexes 3.8.0,
    /// `WITHOUT ROWID` 3.8.2, indexes on expressions 3.9.0, `STRICT` tables 3.37.0, the newest. The store's statements
    /// use UPSERT, 3.24.0. The macOS 26 SDK's SQLite is 3.51.0.
    @Test func `the system SQLite has every feature the schema uses`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let (version, tables, indexes) = try await fixture.pool.read { connection in
            let schema = { (type: String) in
                try Row.fetchAll(
                    connection,
                    sql: "SELECT name, sql FROM sqlite_schema WHERE type = ? AND sql IS NOT NULL",
                    arguments: [type]
                ).map { (name: $0["name"] as String, sql: $0["sql"] as String) }
            }
            let version = try String.fetchOne(connection, sql: "SELECT sqlite_version()") ?? ""
            return try (version, schema("table"), schema("index"))
        }
        func names(_ entries: [(name: String, sql: String)], where test: (String) -> Bool) -> [String] {
            entries.filter { test($0.sql) }.map(\.name).sorted()
        }
        let withoutRowID = names(tables) { $0.contains("WITHOUT ROWID") }
        #expect(withoutRowID.filter { !$0.hasPrefix("metric_") } == [
            "contact", "flow_coverage", "flow_gap", "program_answer",
        ])
        #expect(names(tables) { $0.contains(") STRICT") }
            == (FlowRows.tables + ["program_answer", "program_answer_debt", "persons_browser", "own_browsers_used"])
            .sorted())
        #expect(names(indexes) { $0.contains(" WHERE ") } == [
            "flow_minute_destination", "flow_open_connection", "flow_process", "flow_session_first_seen",
            "persons_browser_unsigned",
        ])
        #expect(names(indexes) { $0.contains("ifnull(") } == ["flow_hour_key", "flow_minute_key"])

        let parts = version.split(separator: ".").compactMap { Int($0) }
        #expect(parts.count == 3, "SQLite \(version)")
        #expect(parts.lexicographicallyPrecedes([3, 37, 0]) == false, "SQLite \(version) is older than 3.37.0")
    }
}
