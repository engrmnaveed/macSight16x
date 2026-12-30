// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// The CHECKs of migrations `flows-1`, `flows-2` and `flows-3`: the database itself refuses what must never be stored
/// (store.md §15).
struct FlowsSchemaCheckTests {
    @Test func `the migration makes the one destination not kept, with id 1, and the graph is accepted`() async throws {
        let empty = try await FlowsDatabase.make(withGraph: false)
        let made = try await empty.pool.read { connection in
            try Row.fetchAll(connection, sql: "SELECT id, key FROM destination").map {
                ($0["id"] as Int, $0["key"] as Data)
            }
        }
        #expect(made.count == 1)
        #expect(made.first?.0 == 1)
        #expect(made.first?.1 == Data([0x04]))

        let fixture = try await FlowsDatabase.make()
        let problems = try await fixture.pool.read { connection in
            try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
        }
        #expect(problems == 0)
    }

    @Test func `each CHECK broken once is refused, by that CHECK`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for check in FlowCheckCases.all {
                let refusal = FlowsDatabase.refusal { try FlowRows.write(check.table, check.row, in: connection) }
                #expect(refusal?.code == .SQLITE_CONSTRAINT_CHECK, "\(check.testDescription)")
                #expect(refusal?.message == "CHECK constraint failed: " + check.constraint, "\(check.testDescription)")
            }
        }
    }

    /// A CHECK that no case breaks is a defect; so is a case that names a CHECK the schema does not have, and a CHECK
    /// with no name, which a refusal could not name.
    @Test func `every CHECK of the flow tables is named and broken by some case`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let tables = try await fixture.pool.read(FlowsDatabase.tableSQL)
        var named: Set<String> = []
        var unnamed = 0
        for (table, sql) in tables {
            let names = sql.matches(of: #/CONSTRAINT\s+(\w+)\s+CHECK\s*\(/#).map { table + "." + $0.output.1 }
            named.formUnion(names)
            unnamed += sql.matches(of: #/\bCHECK\s*\(/#).count - names.count
        }
        let broken = Set(FlowCheckCases.all.map { $0.table + "." + $0.constraint })
        #expect(tables.count == FlowRows.tables.count)
        #expect(unnamed == 0, "every CHECK of the flow tables has a name")
        #expect(named.subtracting(broken).sorted() == [], "CHECKs no case breaks")
        #expect(broken.subtracting(named).sorted() == [], "cases naming a CHECK the schema does not have")
    }

    @Test func `right rows are accepted, the values in use for what is not kept included`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for right in FlowRightRows.all {
                let refusal = FlowsDatabase.refusal {
                    try FlowRows.tryAlone(in: connection) { try FlowRows.write(right.table, right.row, in: connection) }
                }
                #expect(refusal == nil, "\(right.testDescription): \(refusal?.message ?? "")")
            }
        }
    }

    /// What a browser's scrub writes over a connection that was stored kept: one UPDATE, the one an update may make to
    /// these columns (store.md §15.4).
    static let scrub = FlowRows.columns([
        "local_address": nil, "local_port": nil, "local_unknown": 3,
        "remote_address": nil, "remote_port": nil, "remote_unknown": 3,
        "host": nil, "host_truncated": 0, "host_source": nil, "host_unknown": 3,
        "new_for_actor": nil, "new_for_actor_unknown": 3, "new_for_mac": nil, "new_for_mac_unknown": 3,
        "destination": FlowRows.notKept, "destination_unknown": nil,
    ])

    static func update(flow id: Int, _ columns: Columns, in connection: Database) throws {
        let assignments = columns.keys.sorted().map { "\($0) = :\($0)" }.joined(separator: ", ")
        let arguments = StatementArguments(columns.mapValues { $0 as (any DatabaseValueConvertible)? })
        try connection.execute(sql: "UPDATE flow SET \(assignments) WHERE id = \(id)", arguments: arguments)
    }

    @Test func `a browser's scrub passes every CHECK, and one that does less is refused`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            let whole = FlowsDatabase.refusal {
                try FlowRows.tryAlone(in: connection) { try Self.update(flow: 1, Self.scrub, in: connection) }
            }
            #expect(whole == nil, "\(whole?.message ?? "")")

            let notReported = Self.scrub.merging(["new_for_mac_unknown": 2.databaseValue]) { $1 }
            let partial: [String: (columns: Columns, constraint: String)] = [
                "the local end left": (Self.scrub.filter { !$0.key.hasPrefix("local_") }, "far_end_not_kept_whole"),
                "the host left": (Self.scrub.filter { !$0.key.hasPrefix("host") }, "far_end_not_kept_whole"),
                "first contact left": (Self.scrub.filter { !$0.key.hasPrefix("new_for_") }, "far_end_not_kept_whole"),
                "this Mac's first contact not reported": (notReported, "far_end_not_kept_whole"),
                "the destination left on the address's row": (
                    Self.scrub.filter { !$0.key.hasPrefix("destination") },
                    "far_end_not_kept_destination"
                ),
            ]
            for (label, scrub) in partial {
                let refusal = FlowsDatabase.refusal {
                    try FlowRows.tryAlone(in: connection) { try Self.update(flow: 1, scrub.columns, in: connection) }
                }
                #expect(refusal?.message == "CHECK constraint failed: " + scrub.constraint, "\(label)")
            }
        }
    }

    @Test func `every column that must be stated refuses NULL`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            var refused = 0
            for table in FlowRows.tables {
                let columns = try String.fetchAll(
                    connection,
                    sql: "SELECT name FROM pragma_table_info(?) WHERE \"notnull\" = 1",
                    arguments: [table]
                )
                for column in columns {
                    let row = FlowRows.fresh(table, [column: .null])
                    let refusal = FlowsDatabase.refusal { try FlowRows.write(table, row, in: connection) }
                    #expect(refusal?.code == .SQLITE_CONSTRAINT_NOTNULL, "\(table).\(column)")
                    refused += 1
                }
            }
            #expect(refused == 94, "the columns of the flow tables declared NOT NULL")
        }
    }
}
