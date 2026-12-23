// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// "Delete everything" is one erase after another, each of its own tables. A table that none of them empties would
/// outlive it, and nobody would be told. So every table there is belongs to one of them here, and a migration that
/// adds a table fails this test until it does.
struct EraseCoverageTests {
    /// The tables of the vitals, which `MetricsStore.eraseAll()` empties. Its progress keeps its one row, cleared.
    private static let vitals: Set = [
        "metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap", "metric_progress",
    ]

    /// The connections, whose erase is a later piece of M2-07: until it is here, the test shows that no other erase
    /// takes them for its own.
    private static let connections = Set(FlowRows.tables)

    /// The person's answers, which `ProgramAnswerStore.eraseAll()` empties, and the mark it takes away once no copy of
    /// one is left.
    private static let answers: Set = ["program_answer", "program_answer_debt"]

    @Test func `every table is emptied by one erase, or is waiting for its own`() async throws {
        let fixture = try await AnswerFixture.make()
        let pool = fixture.flows.pool
        try await pool.write { connection in
            for identifier in StoreMigrations.identifiers {
                try MigrationTests.sampleRows[identifier]?.insert(connection)
            }
            try connection.execute(sql: StoreSQL.answersDebtOwed)
        }
        let filled = try await pool.read(MigrationTests.contents)
        let known = Self.vitals.union(Self.connections).union(Self.answers)
        #expect(Set(filled.keys).subtracting(known) == [], "tables that no erase empties")
        #expect(known.subtracting(filled.keys) == [], "tables that are not there")
        #expect(filled.filter(\.value.isEmpty).keys.sorted() == [], "tables with no row to erase")

        try await fixture.store.eraseAll()
        let withoutAnswers = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(filled, withoutAnswers) == Self.answers)
        try await MetricsStore(database: fixture.flows.database, clock: fixture.clock).eraseAll()
        let withoutVitals = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(withoutAnswers, withoutVitals) == Self.vitals)

        let emptied = Self.vitals.union(Self.answers).subtracting(["metric_progress"])
        #expect(Set(withoutVitals.filter(\.value.isEmpty).keys) == emptied)
        #expect(withoutVitals["metric_progress"]?.count == 1)
    }

    private typealias Contents = [String: [[DatabaseValue]]]

    /// The tables whose rows differ.
    private static func changed(_ before: Contents, _ after: Contents) -> Set<String> {
        Set(before.keys.filter { before[$0] != after[$0] })
    }
}
