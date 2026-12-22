// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// The indexes of migration `flows-1`, and what they spare the daily jobs (store.md §15).
struct FlowsSchemaIndexTests {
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

    /// The tables a statement reads whole, by name, from SQLite's own program for it (`EXPLAIN`): a cursor that is
    /// rewound to its first entry, or to its last, walks its b-tree, whether that is the table's own or one of its
    /// indexes. A search seeks instead, even where SQLite also opens a b-tree it does not walk, as it opens a
    /// `WITHOUT ROWID` table beside the index it searches.
    static func tablesScanned(by sql: String, _ connection: Database) throws -> Set<String> {
        let trees = try Row.fetchAll(
            connection,
            sql: "SELECT rootpage, tbl_name FROM sqlite_schema WHERE type IN ('table', 'index') AND rootpage > 0"
        )
        let byRoot = Dictionary(
            trees.map { ($0["rootpage"] as Int, $0["tbl_name"] as String) },
            uniquingKeysWith: { first, _ in first }
        )
        let explained = try connection.makeStatement(sql: "EXPLAIN " + sql)
        // The program is the same whatever the arguments, so a statement that takes some is explained with none bound.
        explained.setUncheckedArguments([])
        let program = try Row.fetchAll(explained)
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

    /// An index that does not lead with the reference still lets SQLite walk it whole: the test above must count that
    /// as a scan. Shown with `flow_minute`'s index on `destination` replaced by one on (minute, destination).
    @Test func `walking a whole index counts as scanning its table`() async throws {
        let fixture = try await FlowsDatabase.make()
        let scanned = try await fixture.pool.write { connection in
            var scanned: Set<String> = []
            try FlowRows.tryAlone(in: connection) {
                try connection.execute(sql: """
                DROP INDEX flow_minute_destination;
                CREATE INDEX flow_minute_minute_destination ON flow_minute (minute, destination)
                """)
                scanned = try Self.tablesScanned(by: "DELETE FROM destination WHERE id = 20", connection)
            }
            return scanned
        }
        #expect(scanned.contains("flow_minute"), "\(scanned.sorted())")
    }
}
