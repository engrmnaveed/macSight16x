// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// Migration `browsers-1`: what the table of the person's browsers takes, and what it refuses whoever writes it
/// (store.md §19). Every app is made up.
struct PersonsBrowserSchemaTests {
    static let table = "persons_browser"

    /// A right row. Each case below changes one thing in it.
    static let right = FlowRows.columns([
        "place": "/Applications/Example Web.app", "team_id": "EXAMPLETM1", "signing_id": "com.example.web",
        "program": "Example Web", "name": "Example Web", "ground": 0, "since": FlowRows.start,
    ])

    /// The same app with no signature to know it by.
    static let unsigned = right.merging(FlowRows.columns(["team_id": nil, "signing_id": nil, "program": nil])) { $1 }

    /// The CHECK a row must be refused by, and what is wrong with the row.
    struct Broken: Sendable {
        let constraint: String
        let label: String
        let changes: Columns

        init(_ constraint: String, _ label: String, _ changes: Columns) {
            self.constraint = constraint
            self.label = label
            self.changes = changes
        }

        init(_ constraint: String, _ label: String, _ column: String, _ value: any DatabaseValueConvertible) {
            self.init(constraint, label, [column: value.databaseValue])
        }
    }

    static let broken = [
        Broken("browser_place", "nothing", "place", ""),
        Broken("browser_place", "the whole disk", "place", "/"),
        Broken("browser_place", "a path from nowhere", "place", "Applications/Example Web.app"),
        Broken("browser_place", "a slash at the end", "place", "/Applications/Example Web.app/"),
        Broken("browser_place", "a NUL", "place", "/Applications/Example\0Web.app"),
        Broken("browser_place", "one byte too many", "place", "/" + String(repeating: "a", count: 4096)),
        Broken("browser_team", "nine characters", "team_id", "EXAMPLETM"),
        Broken("browser_team", "a small letter", "team_id", "EXAMPLETm1"),
        Broken("browser_team", "a path after a NUL, ten bytes in all", "team_id", "EXAM\0/opt/"),
        Broken("browser_identifier", "nothing", "signing_id", ""),
        Broken("browser_identifier", "a path", "signing_id", "/opt/example/bin/example-web"),
        Broken("browser_identifier", "a path after a NUL", "signing_id", "com.example\0/opt/example"),
        Broken("browser_identifier", "one byte too many", "signing_id", String(repeating: "a", count: 257)),
        Broken("browser_program", "nothing", "program", ""),
        Broken("browser_program", "a path", "program", "MacOS/Example Web"),
        Broken("browser_program", "a NUL", "program", "Example\0Web"),
        Broken("browser_program", "one byte too many", "program", String(repeating: "a", count: 4097)),
        Broken("browser_name", "one byte too many", "name", String(repeating: "a", count: 4097)),
        Broken("browser_ground", "one that is none", "ground", 2),
        Broken("browser_ground", "less than any", "ground", -1),
        Broken("browser_signature_whole", "no team", ["team_id": .null]),
        Broken("browser_signature_whole", "no identifier", ["signing_id": .null]),
        Broken("browser_signature_whole", "no file name", ["program": .null]),
        Broken("browser_signature_whole", "a file name alone", ["team_id": .null, "signing_id": .null]),
    ]

    private static func write(_ row: Columns, in connection: Database) throws {
        try FlowRows.write(table, row, in: connection)
    }

    @Test func `each CHECK broken once is refused, by that CHECK`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        try await fixture.pool.write { connection in
            for row in Self.broken {
                let refusal = FlowsDatabase.refusal {
                    try Self.write(Self.right.merging(row.changes) { $1 }, in: connection)
                }
                #expect(
                    refusal?.message == "CHECK constraint failed: " + row.constraint,
                    "\(row.constraint): \(row.label)"
                )
            }
            let written = try Int.fetchOne(connection, sql: "SELECT count(*) FROM persons_browser")
            #expect(written == 0)
        }
    }

    @Test func `every CHECK is named and broken by some case`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let stored = try await fixture.pool.read { connection in
            try String.fetchOne(connection, sql: "SELECT sql FROM sqlite_schema WHERE name = 'persons_browser'")
        }
        let sql = try #require(stored)
        let named = Set(sql.matches(of: #/CONSTRAINT\s+(\w+)\s+CHECK\s*\(/#).map { String($0.output.1) })
        #expect(sql.matches(of: #/\bCHECK\s*\(/#).count == named.count, "every CHECK has a name of its own")
        #expect(named == Set(Self.broken.map(\.constraint)))
    }

    @Test func `one place has one row for each signature, and one for an app with none`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let changes = [
            Columns(), FlowRows.columns(["place": "/Volumes/Work/Example Web.app"]),
            FlowRows.columns(["place": "/applications/example web.app"]),
        ]
        let rows = changes.flatMap { change in
            [Self.right, Self.unsigned].map { $0.merging(change) { $1 } }
        } + [Self.right.merging(FlowRows.columns(["team_id": "EXAMPLETM2"])) { $1 }]
        try await fixture.pool.write { connection in
            for row in rows {
                try Self.write(row, in: connection)
            }
            for row in rows {
                let refusal = FlowsDatabase.refusal { try Self.write(row, in: connection) }
                #expect(refusal?.code == .SQLITE_CONSTRAINT_UNIQUE)
            }
            #expect(try Int.fetchOne(connection, sql: "SELECT count(*) FROM persons_browser") == rows.count)
        }
    }

    @Test func `the number of the own list is one row, and at least 1`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        try await fixture.pool.write { connection in
            for (id, sequence, constraint) in [(1, 0, "own_browsers_sequence"), (2, 1, "own_browsers_one")] {
                let row = FlowRows.columns(["id": id, "sequence": sequence])
                let refusal = FlowsDatabase.refusal { try FlowRows.write("own_browsers_used", row, in: connection) }
                #expect(refusal?.message == "CHECK constraint failed: " + constraint)
            }
        }
    }
}
