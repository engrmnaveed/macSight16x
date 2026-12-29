// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// Every table of `flows-1` is `STRICT`: a column holds only its declared type, so text, a blob or a fraction can never
/// stand where a number, an identifier or a count belongs (store.md §15).
struct FlowsSchemaTypeTests {
    /// A value of the wrong type for its column.
    struct WrongType: Sendable, CustomTestStringConvertible {
        let table: String
        let column: String
        let label: String
        let value: DatabaseValue

        var testDescription: String {
            "\(table).\(column): \(label)"
        }
    }

    static func wrong(_ table: String, _ column: String, _ label: String, _ value: some DatabaseValueConvertible)
        -> WrongType
    {
        WrongType(table: table, column: column, label: label, value: value.databaseValue)
    }

    static let wrongTypes = [
        wrong("flow", "rev", "a fraction", 1.5),
        wrong("flow", "rev", "text", "one"),
        wrong("flow", "first_seen", "text in a time", "yesterday"),
        wrong("flow", "first_seen", "a blob in a time", Data([0])),
        wrong("flow", "local_port", "a fraction in a port", 443.5),
        wrong("flow", "transport", "a fraction in a code", 1.5),
        wrong("flow", "join_flags", "a fraction in a mask", 1.5),
        wrong("flow", "connection", "an identifier as text", "0123456789abcdef"),
        wrong("flow", "local_address", "an address as text", "abcd"),
        wrong("flow", "host", "a blob in text", Data("api.example.com".utf8)),
        wrong("flow_run", "cov_host", "a fraction in a code", 1.5),
        wrong("flow_run", "name_sources", "a fraction in a mask", 1.5),
        wrong("flow_run", "started", "text in a time", "now"),
        wrong("actor", "uuid", "an identifier as text", "0123456789abcdef"),
        wrong("actor", "key", "a number in a key", 5),
        wrong("actor", "key", "text in a key", "/Applications/Other.app"),
        wrong("session", "project_uuid", "a project as text", "0123456789abcdef"),
        wrong("session", "root_start", "a fraction in a start", 1.5),
        wrong("process", "path", "a blob in a path", Data("/bin/sh".utf8)),
        wrong("destination", "key", "a key as text", "\u{01}abcd"),
        wrong("flow_gap", "reason", "a fraction in a reason", 2.5),
        wrong("flow_coverage", "minute", "a fraction in a minute", Double(FlowRows.minute + 60) + 0.5),
        wrong("flow_coverage", "unreadable", "a fraction in a count", 0.5),
        wrong("flow_minute", "connections", "a fraction in a count", 2.5),
        wrong("flow_minute", "connections", "text in a count", "many"),
        wrong("flow_hour", "hour", "a fraction in an hour", Double(FlowRows.hour + 3600) + 0.5),
        wrong("flow_progress", "next_rev", "a fraction in a revision", 2.5),
    ]

    /// The tables of the person's answers and of their browsers, which came after them, are STRICT too.
    @Test func `every flow table is STRICT, and the metrics tables are as they were`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let strict = try await fixture.pool.read { connection in
            try Row.fetchAll(connection, sql: """
            SELECT name, strict FROM pragma_table_list WHERE schema = 'main' AND type = 'table'
              AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
            """).map { ($0["name"] as String, $0["strict"] as Int) }
        }
        let strictTables = Set(FlowRows.tables)
            .union(["program_answer", "program_answer_debt", "persons_browser", "own_browsers_used"])
        #expect(Set(strict.filter { $0.1 == 1 }.map(\.0)) == strictTables)
        #expect(strict.filter { $0.1 == 0 }.allSatisfy { $0.0.hasPrefix("metric_") })
    }

    @Test func `a value of the wrong type is refused by its column's type`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for wrong in Self.wrongTypes {
                let row = FlowRows.fresh(wrong.table, [wrong.column: wrong.value])
                let refusal = FlowsDatabase.refusal { try FlowRows.write(wrong.table, row, in: connection) }
                #expect(refusal?.code == .SQLITE_CONSTRAINT_DATATYPE, "\(wrong.testDescription)")
            }
        }
    }

    /// A `STRICT` column takes a value that is its type in another form: a whole number in a time, a whole number
    /// written as a fraction in a count. Each reads back in the column's type.
    @Test func `a value in another form of the column's type is stored as that type`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            let row = FlowRows.fresh("flow", FlowRows.columns(["first_seen": 1_796_342_405, "rev": 10.0]))
            try FlowRows.write("flow", row, in: connection)
            let types = try Row.fetchOne(connection, sql: """
            SELECT typeof(first_seen), typeof(rev) FROM flow WHERE id = 10
            """)
            #expect(types.map { [$0[0], $0[1]] as [String] } == ["real", "integer"])
        }
    }
}
