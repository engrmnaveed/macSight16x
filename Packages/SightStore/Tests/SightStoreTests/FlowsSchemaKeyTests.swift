// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// The keys of migration `flows-1`: references, what is unique, and the indexes (store.md §15).
struct FlowsSchemaKeyTests {
    /// A reference from a child table's column to a parent table's `id`.
    struct Reference: Sendable, Hashable, CustomTestStringConvertible {
        let child: String
        let column: String
        let parent: String

        var testDescription: String {
            "\(child).\(column) → \(parent)"
        }
    }

    /// Every reference, each with no action on delete or update: a row still named cannot be deleted, so retention and
    /// erasing delete the rows that name a row before it (store.md §15).
    static let references = [
        Reference(child: "session", column: "actor", parent: "actor"),
        Reference(child: "session", column: "outer", parent: "session"),
        Reference(child: "process", column: "actor", parent: "actor"),
        Reference(child: "process", column: "session", parent: "session"),
        Reference(child: "contact", column: "actor", parent: "actor"),
        Reference(child: "contact", column: "destination", parent: "destination"),
        Reference(child: "flow", column: "run", parent: "flow_run"),
        Reference(child: "flow", column: "process", parent: "process"),
        Reference(child: "flow", column: "actor", parent: "actor"),
        Reference(child: "flow", column: "session", parent: "session"),
        Reference(child: "flow", column: "destination", parent: "destination"),
        Reference(child: "flow_coverage", column: "run", parent: "flow_run"),
        Reference(child: "flow_minute", column: "actor", parent: "actor"),
        Reference(child: "flow_minute", column: "session", parent: "session"),
        Reference(child: "flow_minute", column: "destination", parent: "destination"),
        Reference(child: "flow_hour", column: "actor", parent: "actor"),
        Reference(child: "flow_hour", column: "session", parent: "session"),
    ]

    /// A parent row, id 20, that nothing names yet.
    static let parents: [String: Columns] = [
        "flow_run": FlowRows.fresh("flow_run", FlowRows.columns(["id": 20])),
        "actor": FlowRows.fresh("actor", FlowRows.columns([
            "id": 20, "uuid": FlowRows.uuid(0xB0), "key": Data("/Applications/Parent.app".utf8),
        ])),
        "session": FlowRows.fresh("session", FlowRows.columns([
            "id": 20, "uuid": FlowRows.uuid(0x5C), "root_pid": 6000,
        ])),
        "process": FlowRows.fresh("process", FlowRows.columns(["id": 20, "pid": 6000])),
        "destination": FlowRows.fresh("destination", FlowRows.columns([
            "id": 20, "key": Data([1, 198, 51, 100, 20]),
        ])),
    ]

    @Test func `every reference is declared, with no action on delete or update`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let declared = try await fixture.pool.read { connection in
            var declared: [Reference] = []
            for table in FlowRows.tables {
                let rows = try Row.fetchAll(
                    connection,
                    sql: "SELECT * FROM pragma_foreign_key_list(?)",
                    arguments: [table]
                )
                for row in rows {
                    let actions = [row["on_update"], row["on_delete"], row["match"]] as [String]
                    let target: String? = row["to"]
                    #expect(actions == ["NO ACTION", "NO ACTION", "NONE"], "\(table)")
                    #expect(target == "id", "\(table)")
                    declared.append(Reference(child: table, column: row["from"], parent: row["table"]))
                }
            }
            return declared
        }
        #expect(Set(declared) == Set(Self.references))
        #expect(declared.count == Self.references.count)
    }

    @Test(arguments: references)
    func `a reference to no row is refused, and a row still named cannot be deleted`(
        reference: Reference
    ) async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            let dangling = FlowRows.fresh(reference.child, [reference.column: 999.databaseValue])
            let refusal = FlowsDatabase.refusal { try FlowRows.write(reference.child, dangling, in: connection) }
            #expect(refusal?.code == .SQLITE_CONSTRAINT_FOREIGNKEY)

            try FlowRows.write(reference.parent, Self.parents[reference.parent] ?? [:], in: connection)
            try FlowRows.write(
                reference.child,
                FlowRows.fresh(reference.child, [reference.column: 20.databaseValue]),
                in: connection
            )
            let named = FlowsDatabase.refusal {
                try connection.execute(sql: "DELETE FROM \(reference.parent) WHERE id = 20")
            }
            #expect(named?.code == .SQLITE_CONSTRAINT_FOREIGNKEY)

            try connection.execute(sql: "DELETE FROM \(reference.child) WHERE \(reference.column) = 20")
            try connection.execute(sql: "DELETE FROM \(reference.parent) WHERE id = 20")
            #expect(try Int.fetchOne(connection, sql: "SELECT count(*) FROM \(reference.parent) WHERE id = 20") == 0)
            #expect(try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").isEmpty)
        }
    }

    /// Erasing deletes every activity row; one order, the rows that name others first, breaks no reference, even with
    /// a session that names another as its outer session.
    @Test func `every row can be deleted, the rows that name others first`() async throws {
        let fixture = try await FlowsDatabase.make()
        let left = try await fixture.pool.write { connection in
            try FlowRows.write("session", FlowRows.fresh("session"), in: connection)
            for table in FlowRows.tables.reversed() where table != "flow_progress" {
                try connection.execute(sql: "DELETE FROM " + table)
            }
            return try FlowRows.tables.map { try Int.fetchOne(connection, sql: "SELECT count(*) FROM " + $0) ?? -1 }
        }
        #expect(left == FlowRows.tables.map { $0 == "flow_progress" ? 1 : 0 })
    }

    /// A row that repeats a key the graph already holds.
    struct Repeat: Sendable, CustomTestStringConvertible {
        let table: String
        let label: String
        let changes: Columns
        let code: ResultCode

        var testDescription: String {
            "\(table): \(label)"
        }
    }

    static func repeated(
        _ table: String,
        _ label: String,
        _ changes: KeyValuePairs<String, (any DatabaseValueConvertible)?>,
        _ code: ResultCode = .SQLITE_CONSTRAINT_UNIQUE
    ) -> Repeat {
        Repeat(table: table, label: label, changes: FlowRows.columns(changes), code: code)
    }

    static let repeats = [
        repeated("actor", "an actor identifier", ["uuid": FlowRows.uuid(0xA1)]),
        repeated("actor", "an actor key", ["key": Data("/Applications/Example.app".utf8)]),
        repeated("session", "a session identifier", ["uuid": FlowRows.uuid(0x51)]),
        repeated("session", "a session's root", ["root_pid": 4242]),
        repeated("process", "a process", ["pid": 4242]),
        repeated("destination", "an address", ["key": Data([1]) + FlowRows.remoteAddress]),
        repeated("destination", "a second destination not kept", ["key": Data([4])]),
        repeated("contact", "an actor's contact", ["actor": 2], .SQLITE_CONSTRAINT_PRIMARYKEY),
        repeated("flow", "an open connection", ["connection": FlowRows.uuid(0xC1)]),
        repeated("flow", "a revision", ["rev": 1]),
        repeated(
            "flow_gap",
            "a gap",
            ["stream": 0, "start": FlowRows.start + 60, "finish": FlowRows.start + 90],
            .SQLITE_CONSTRAINT_PRIMARYKEY
        ),
        repeated("flow_coverage", "a run's minute", ["minute": FlowRows.minute], .SQLITE_CONSTRAINT_PRIMARYKEY),
        repeated("flow_minute", "a minute's key", ["minute": FlowRows.minute]),
        repeated("flow_hour", "an hour's key", ["hour": FlowRows.hour, "class": 0, "service_key": nil]),
    ]

    @Test func `a key the graph holds is refused a second time`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for repeated in Self.repeats {
                let row = FlowRows.fresh(repeated.table, repeated.changes)
                let refusal = FlowsDatabase.refusal { try FlowRows.write(repeated.table, row, in: connection) }
                #expect(refusal?.code == repeated.code, "\(repeated.testDescription)")
            }
        }
    }

    @Test func `only an open connection's identifier is unique`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            let again = FlowRows.fresh("flow", ["connection": FlowRows.uuid(0xC1).databaseValue])
            let whileOpen = FlowsDatabase.refusal { try FlowRows.write("flow", again, in: connection) }
            #expect(whileOpen?.code == .SQLITE_CONSTRAINT_UNIQUE)

            let close = "UPDATE flow SET end_time = last_seen, end_exact = 0, end_in_gap = 0 WHERE id = 1"
            try connection.execute(sql: close)
            try FlowRows.write("flow", again, in: connection)
            let ended = FlowRows.fresh("flow", FlowRows.columns([
                "id": 11, "connection": FlowRows.uuid(0xC1), "rev": 11, "end_time": FlowRows.start + 110,
                "end_exact": 0, "end_in_gap": 0,
            ]))
            try FlowRows.write("flow", ended, in: connection)
            let count = try Int.fetchOne(
                connection,
                sql: "SELECT count(*) FROM flow WHERE connection = ?",
                arguments: [FlowRows.uuid(0xC1)]
            )
            #expect(count == 3)
        }
    }

    @Test func `a roll-up's key takes no session as one key, and an upsert on its expression`() async throws {
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            let noSession = FlowRows.fresh("flow_minute", ["session": .null])
            try FlowRows.write("flow_minute", noSession, in: connection)
            let again = FlowsDatabase.refusal { try FlowRows.write("flow_minute", noSession, in: connection) }
            #expect(again?.code == .SQLITE_CONSTRAINT_UNIQUE)

            let noDestination = FlowRows.fresh("flow_minute", ["destination": .null])
            try FlowRows.write("flow_minute", noDestination, in: connection)
            let neither = FlowRows.fresh("flow_minute", ["destination": .null, "session": .null])
            try FlowRows.write("flow_minute", neither, in: connection)
            for row in [noDestination, neither] {
                let twice = FlowsDatabase.refusal { try FlowRows.write("flow_minute", row, in: connection) }
                #expect(twice?.code == .SQLITE_CONSTRAINT_UNIQUE, "a destination not known is one key")
            }

            try connection.execute(sql: """
            INSERT INTO flow_minute (minute, source, actor, session, destination, connections, exact_starts, ended,
              bytes_sent, bytes_received, bytes_known, bytes_unknown)
            VALUES (?, 0, 2, NULL, 1, 3, 1, 1, NULL, NULL, 0, 3)
            ON CONFLICT (minute, source, actor, ifnull(session, -1), ifnull(destination, -1)) DO UPDATE SET
              connections = excluded.connections, exact_starts = excluded.exact_starts, ended = excluded.ended,
              bytes_known = excluded.bytes_known, bytes_unknown = excluded.bytes_unknown
            """, arguments: [FlowRows.minute + 60])
            let counts = try Int.fetchAll(
                connection,
                sql: "SELECT connections FROM flow_minute WHERE minute = ? AND session IS NULL AND destination = 1",
                arguments: [FlowRows.minute + 60]
            )
            #expect(counts == [3])

            let hourWithout = FlowRows.fresh("flow_hour", FlowRows.columns([
                "class": 0, "service_key": nil, "session": nil,
            ]))
            try FlowRows.write("flow_hour", hourWithout, in: connection)
            let hourAgain = FlowsDatabase.refusal { try FlowRows.write("flow_hour", hourWithout, in: connection) }
            #expect(hourAgain?.code == .SQLITE_CONSTRAINT_UNIQUE)
            let another = FlowRows.fresh("flow_hour", ["service_key": "another-service".databaseValue])
            try FlowRows.write("flow_hour", another, in: connection)
        }
    }

    /// The tables a statement reads whole, by name, from SQLite's own program for it (`EXPLAIN`): a table cursor that
    /// is rewound to its first row, or to its last, walks the table. A search through an index seeks instead, even
    /// where SQLite also opens the table, as it does for a `WITHOUT ROWID` table.
    static func tablesScanned(by sql: String, _ connection: Database) throws -> Set<String> {
        let tables = try Row.fetchAll(connection, sql: "SELECT rootpage, name FROM sqlite_schema WHERE type = 'table'")
        let byRoot = Dictionary(
            tables.map { ($0["rootpage"] as Int, $0["name"] as String) },
            uniquingKeysWith: { first, _ in first }
        )
        let program = try Row.fetchAll(connection, sql: "EXPLAIN " + sql)
        let opcode = { (row: Row) in row["opcode"] as String }
        let rewound = Set(program.filter { ["Rewind", "Last"].contains(opcode($0)) }.map { $0["p1"] as Int })
        let opened = program.filter { opcode($0) == "OpenRead" && rewound.contains($0["p1"] as Int) }
        return Set(opened.compactMap { byRoot[$0["p2"] as Int] })
    }

    /// Retention deletes processes and destinations nothing names any more, each day: finding what names one must
    /// not read the whole of `flow`, `flow_minute` or `contact`.
    @Test func `deleting a process or a destination finds what names it through an index`() async throws {
        let statements = [
            "DELETE FROM process WHERE id = 20",
            "SELECT id FROM process WHERE NOT EXISTS (SELECT 1 FROM flow WHERE flow.process = process.id)",
            "DELETE FROM destination WHERE id = 20",
            """
            SELECT id FROM destination
            WHERE NOT EXISTS (SELECT 1 FROM flow WHERE flow.destination = destination.id)
              AND NOT EXISTS (SELECT 1 FROM flow_minute WHERE flow_minute.destination = destination.id)
              AND NOT EXISTS (SELECT 1 FROM contact WHERE contact.destination = destination.id)
            """,
        ]
        let fixture = try await FlowsDatabase.make()
        let scanned = try await fixture.pool.read { connection in
            try statements.map { try Self.tablesScanned(by: $0, connection) }
        }
        for (statement, tables) in zip(statements, scanned) {
            #expect(tables.isDisjoint(with: ["flow", "flow_minute", "contact"]), "\(statement): \(tables.sorted())")
        }
    }

    /// The indexes, read back from the schema: exactly these, with these columns and conditions.
    static let indexes = [
        "contact_destination": "CREATE INDEX contact_destination ON contact (destination)",
        "flow_process": "CREATE INDEX flow_process ON flow (process) WHERE process IS NOT NULL",
        "flow_minute_destination": """
        CREATE INDEX flow_minute_destination ON flow_minute (destination) WHERE destination IS NOT NULL
        """,
        "flow_actor_first_seen": "CREATE INDEX flow_actor_first_seen ON flow (actor, first_seen)",
        "flow_destination_first_seen": "CREATE INDEX flow_destination_first_seen ON flow (destination, first_seen)",
        "flow_first_seen": "CREATE INDEX flow_first_seen ON flow (first_seen)",
        "flow_hour_key": """
        CREATE UNIQUE INDEX flow_hour_key
          ON flow_hour (hour, source, actor, ifnull(session, -1), class, ifnull(service_key, ''))
        """,
        "flow_minute_key": """
        CREATE UNIQUE INDEX flow_minute_key
          ON flow_minute (minute, source, actor, ifnull(session, -1), ifnull(destination, -1))
        """,
        "flow_open_connection": "CREATE UNIQUE INDEX flow_open_connection ON flow (connection) WHERE end_time IS NULL",
        "flow_rev": "CREATE UNIQUE INDEX flow_rev ON flow (rev)",
        "flow_session_first_seen": """
        CREATE INDEX flow_session_first_seen ON flow (session, first_seen) WHERE session IS NOT NULL
        """,
    ]

    @Test func `the indexes are exactly these, read back from the schema`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let found = try await fixture.pool.read { connection in
            try Row.fetchAll(connection, sql: """
            SELECT name, sql FROM sqlite_schema
            WHERE type = 'index' AND sql IS NOT NULL AND (tbl_name LIKE 'flow%' OR tbl_name IN
              ('actor', 'session', 'process', 'destination', 'contact'))
            """).map { ($0["name"] as String, $0["sql"] as String) }
        }
        #expect(Dictionary(uniqueKeysWithValues: found) == Self.indexes)
    }
}
