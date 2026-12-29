// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// "Delete everything" is one erase after another, each of its own tables. A table that none of them empties would
/// outlive it, and nobody would be told. So every table there is belongs to one of them here, or is one of the few that
/// are to stay and that the documents name, and a migration that adds a table fails this test until it does.
struct EraseCoverageTests {
    /// The tables of the vitals, which `MetricsStore.eraseAll()` empties. Its progress keeps its one row, cleared.
    private static let vitals: Set = [
        "metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap", "metric_progress",
    ]

    /// The connections and what they name, which `FlowStore.eraseActivity(at:)` empties. The destination not kept and
    /// the one row of their progress stay.
    private static let connections = Set(FlowRows.tables)

    /// The person's answers, which `ProgramAnswerStore.eraseAll()` empties, and the mark it takes away once no copy of
    /// one is left.
    private static let answers: Set = ["program_answer", "program_answer_debt"]

    /// The person's own browsers, and the number of the last list of Sight's own (`../decisions.md` #196 d; store.md
    /// §19). Without them Sight would store at once where those browsers connect.
    private static let stays: Set = ["persons_browser", "own_browsers_used"]

    @Test func `every table is emptied by one erase, but for the person's browsers`() async throws {
        let fixture = try await AnswerFixture.make()
        let pool = fixture.flows.pool
        try await pool.write { connection in
            for identifier in StoreMigrations.identifiers {
                try MigrationTests.sampleRows[identifier]?.insert(connection)
            }
            try connection.execute(sql: StoreSQL.answersDebtOwed)
        }
        let filled = try await pool.read(MigrationTests.contents)
        let known = Self.vitals.union(Self.connections).union(Self.answers).union(Self.stays)
        #expect(Set(filled.keys).subtracting(known) == [], "tables that no erase empties")
        #expect(known.subtracting(filled.keys) == [], "tables that are not there")
        #expect(filled.filter(\.value.isEmpty).keys.sorted() == [], "tables with no row to erase")

        try await fixture.store.eraseAll()
        let withoutAnswers = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(filled, withoutAnswers) == Self.answers)
        try await MetricsStore(database: fixture.flows.database, clock: fixture.clock).eraseAll()
        let withoutVitals = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(withoutAnswers, withoutVitals) == Self.vitals)
        try await FlowStore(database: fixture.flows.database).eraseActivity(at: Made.time(500))
        let withoutConnections = try await pool.read(MigrationTests.contents)
        #expect(Self.changed(withoutVitals, withoutConnections) == Self.connections)

        let rowStays: Set = ["metric_progress", "flow_progress", "destination"]
        let emptied = known.subtracting(rowStays).subtracting(Self.stays)
        #expect(Set(withoutConnections.filter(\.value.isEmpty).keys) == emptied)
        #expect(rowStays.allSatisfy { withoutConnections[$0]?.count == 1 })
        #expect(Self.changed(filled, withoutConnections) == known.subtracting(Self.stays))
    }

    private typealias Contents = [String: [[DatabaseValue]]]

    /// The tables whose rows differ.
    private static func changed(_ before: Contents, _ after: Contents) -> Set<String> {
        Set(before.keys.filter { before[$0] != after[$0] })
    }
}
