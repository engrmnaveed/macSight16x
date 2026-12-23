// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
@testable import SightStore
import Testing

/// Migration `answers-1`: what the table of the person's answers takes, and what it refuses whoever writes it
/// (store.md §16).
struct ProgramAnswerSchemaTests {
    static let table = "program_answer"

    /// A right row, made up. Each case below changes one thing in it.
    static let right = FlowRows.columns([
        "team_id": "EXAMPLETM1", "signing_id": "com.example.helper", "said": 1, "said_at": FlowRows.start,
        "build": "1",
    ])

    /// The CHECK a row must be refused by, and the one thing that is wrong with the row.
    struct Broken: Sendable {
        let constraint: String
        let label: String
        let changes: Columns

        init(_ constraint: String, _ label: String, _ column: String, _ value: any DatabaseValueConvertible) {
            self.constraint = constraint
            self.label = label
            changes = [column: value.databaseValue]
        }
    }

    static let broken = [
        Broken("answer_team", "nothing", "team_id", ""),
        Broken("answer_team", "nine characters", "team_id", "EXAMPLETM"),
        Broken("answer_team", "eleven characters", "team_id", "EXAMPLETM12"),
        Broken("answer_team", "a small letter", "team_id", "EXAMPLETm1"),
        Broken("answer_team", "a letter of two bytes, ten in all", "team_id", "EXAMPLET\u{C9}"),
        Broken("answer_team", "a mark a pattern has", "team_id", "EXAMPLE*M1"),
        Broken("answer_team", "a path after a NUL, ten bytes in all", "team_id", "EXAM\0/opt/"),
        Broken("answer_team", "a NUL at the end", "team_id", "EXAMPLETM\0"),
        Broken("answer_identifier", "nothing", "signing_id", ""),
        Broken("answer_identifier", "a path", "signing_id", "/opt/example/bin/example-helper"),
        Broken("answer_identifier", "a path after a NUL", "signing_id", "com.example\0/opt/example"),
        Broken("answer_identifier", "a NUL at the end", "signing_id", "com.example.helper\0"),
        Broken("answer_identifier", "a space", "signing_id", "com.example helper"),
        Broken("answer_identifier", "a letter outside ASCII", "signing_id", "com.example.h\u{E9}lper"),
        Broken("answer_identifier", "a query", "signing_id", "x' OR '1'='1"),
        Broken("answer_identifier", "one byte too many", "signing_id", String(repeating: "a", count: 257)),
        Broken("answer_said", "an actor's kind that is no answer", "said", 3),
        Broken("answer_said", "less than any", "said", -1),
        Broken("answer_build", "nothing", "build", ""),
        Broken("answer_build", "a word", "build", "1.0-beta"),
        Broken("answer_build", "a path after a NUL", "build", "1\0/opt/example"),
        Broken("answer_build", "one byte too many", "build", String(repeating: "1", count: 33)),
    ]

    private static func write(_ changes: Columns, in connection: Database) throws {
        try FlowRows.write(table, right.merging(changes) { $1 }, in: connection)
    }

    @Test func `each CHECK broken once is refused, by that CHECK`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        try await fixture.pool.write { connection in
            for row in Self.broken {
                let refusal = FlowsDatabase.refusal { try Self.write(row.changes, in: connection) }
                #expect(refusal?.code == .SQLITE_CONSTRAINT_CHECK, "\(row.constraint): \(row.label)")
                #expect(
                    refusal?.message == "CHECK constraint failed: " + row.constraint,
                    "\(row.constraint): \(row.label)"
                )
            }
            let kept = try Int.fetchOne(connection, sql: "SELECT count(*) FROM program_answer")
            #expect(kept == 0)
        }
    }

    @Test func `every CHECK is named and broken by some case`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let stored = try await fixture.pool.read { connection in
            try String.fetchOne(connection, sql: "SELECT sql FROM sqlite_schema WHERE name = 'program_answer'")
        }
        let sql = try #require(stored)
        let named = Set(sql.matches(of: #/CONSTRAINT\s+(\w+)\s+CHECK\s*\(/#).map { String($0.output.1) })
        #expect(sql.matches(of: #/\bCHECK\s*\(/#).count == named.count, "every CHECK has a name of its own")
        #expect(named == Set(Self.broken.map(\.constraint)))
    }

    @Test func `the longest and the shortest right values are taken, and each of the three answers`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let rows: [Columns] = [
            [:],
            FlowRows.columns(["signing_id": "a"]),
            FlowRows.columns(["signing_id": String(repeating: "a", count: 256)]),
            FlowRows.columns(["signing_id": "A-Za-z0-9._-"]),
            FlowRows.columns(["team_id": "EXAMPLE019"]),
            FlowRows.columns(["team_id": "EXAMPLEAZ9"]),
            FlowRows.columns(["said": 0, "signing_id": "said-0"]),
            FlowRows.columns(["said": 2, "signing_id": "said-2"]),
            FlowRows.columns(["build": String(repeating: "1", count: 32), "signing_id": "longest-build"]),
            FlowRows.columns(["build": "2027.1.14", "signing_id": "points"]),
        ]
        try await fixture.pool.write { connection in
            for (index, row) in rows.enumerated() {
                let refusal = FlowsDatabase.refusal { try Self.write(row, in: connection) }
                #expect(refusal == nil, "row \(index): \(refusal?.message ?? "")")
            }
        }
    }

    /// Missing or of another type, no column is taken: the table is `STRICT`, and none may be NULL.
    @Test func `a column that is missing, or holds another type, is refused`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        try await fixture.pool.write { connection in
            for column in Self.right.keys.sorted() {
                let missing = FlowsDatabase.refusal { try Self.write([column: .null], in: connection) }
                #expect(missing?.code == .SQLITE_CONSTRAINT_NOTNULL, "\(column)")
                let bytes = FlowsDatabase.refusal {
                    try Self.write([column: Data([1, 2, 3]).databaseValue], in: connection)
                }
                #expect(bytes?.code == .SQLITE_CONSTRAINT_DATATYPE, "\(column)")
            }
        }
    }

    @Test func `a signature has one row, whatever the answer, and another team or case is another`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        try await fixture.pool.write { connection in
            try Self.write([:], in: connection)
            let twice = FlowsDatabase.refusal { try Self.write(FlowRows.columns(["said": 0]), in: connection) }
            #expect(twice?.code == .SQLITE_CONSTRAINT_PRIMARYKEY)
            try Self.write(FlowRows.columns(["team_id": "EXAMPLETM2"]), in: connection)
            try Self.write(FlowRows.columns(["signing_id": "com.example.Helper"]), in: connection)
            #expect(try Int.fetchOne(connection, sql: "SELECT count(*) FROM program_answer") == 3)
        }
    }

    // MARK: - The table and the type

    /// Texts one byte away from right ones, as bytes: every byte there is, first, in the middle and last.
    private static let texts: [[UInt8]] = {
        var texts = [[], [UInt8](repeating: 0x61, count: 256), [UInt8](repeating: 0x61, count: 257)]
        let bases = ["com.example.helper", "EXAMPLETM1", "EXAMPLETM"].map { [UInt8]($0.utf8) }
        for base in bases {
            texts.append(base)
            for byte in UInt8.min ... .max {
                for place in [0, base.count / 2, base.count - 1] {
                    var text = base
                    text[place] = byte
                    texts.append(text)
                }
                texts.append(base + [byte])
            }
        }
        return texts
    }()

    /// If the table took what the type refuses, an answer could be stored and never be read. If it refused what the
    /// type takes, a person could answer and not be kept.
    @Test func `the table takes exactly the texts a signature can hold`() async throws {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        let team = "EXAMPLETM1"
        let identifier = "com.example.helper"
        let (teams, identifiers, apart) = try await fixture.pool.write { connection in
            var teams = 0
            var identifiers = 0
            var apart: [String] = []
            for bytes in Self.texts {
                // Bytes that are no text are read back with a mark in their place, which no signature holds.
                let text = String(bytes: bytes, encoding: .utf8) ?? "\u{FFFD}"
                let isTeam = ProgramSignature(storedTeam: text, storedIdentifier: identifier) != nil
                let isIdentifier = ProgramSignature(storedTeam: team, storedIdentifier: text) != nil
                if Self.takes(team: bytes, [UInt8](identifier.utf8), in: connection) != isTeam {
                    apart.append("team " + text)
                }
                if Self.takes(team: [UInt8](team.utf8), bytes, in: connection) != isIdentifier {
                    apart.append("identifier " + text)
                }
                teams += isTeam ? 1 : 0
                identifiers += isIdentifier ? 1 : 0
            }
            return (teams, identifiers, apart)
        }
        #expect(apart == [])
        #expect(teams > 100 && identifiers > 500, "\(teams) and \(identifiers) of \(Self.texts.count) are right")
    }

    /// Whether the table takes a row with these bytes as its two texts, whatever they are. No row is left.
    private static func takes(team: [UInt8], _ identifier: [UInt8], in connection: Database) -> Bool {
        let refusal = FlowsDatabase.refusal {
            try FlowRows.tryAlone(in: connection) {
                try connection.execute(sql: """
                INSERT INTO program_answer (team_id, signing_id, said, said_at, build)
                VALUES (CAST(? AS TEXT), CAST(? AS TEXT), 1, 0, '1')
                """, arguments: [Data(team), Data(identifier)])
            }
        }
        return refusal == nil
    }
}
