// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import SightVitals
import Testing

/// What reaches the person's browsers from elsewhere in the store, which is nothing (store.md §19). An app that went by
/// its age or with something that was cleared would leave the list in silence, and Sight would store where it connects.
/// The erases are `EraseCoverageTests`'.
struct PersonsBrowserStaysTests {
    private static let day = FlowStoreFixture.day

    /// Both tables with rows in them: an app that is a browser with connections, one from 1970, and a number.
    private static func fill(_ flows: FlowsDatabase) async throws {
        try await flows.pool.write { connection in
            try connection.execute(sql: """
            INSERT INTO persons_browser (place, team_id, signing_id, program, name, ground, since) VALUES
              ('/Applications/Browser.app', 'EXAMPLETM1', 'com.example.browser', 'Browser', 'Browser', 0, 1796342400),
              ('/Applications/Example Old.app', NULL, NULL, NULL, 'Example Old', 1, 0);
            INSERT INTO own_browsers_used VALUES (1, 3)
            """)
        }
    }

    private static func rows(_ flows: FlowsDatabase) async throws -> [String: [[DatabaseValue]]] {
        try await flows.pool.read(MigrationTests.contents)
            .filter { ["persons_browser", "own_browsers_used"].contains($0.key) }
    }

    /// The browser that is cleared is one of the person's own, as when they have just added it.
    @Test func `clearing a browser and rebuilding the files leave every app`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let browser = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await fixture.write(MadeFlow.exact(1, browser).opened(fixture.exact))
        try await Self.fill(fixture.flows)
        let kept = try await Self.rows(fixture.flows)
        #expect(kept.mapValues(\.count) == ["persons_browser": 2, "own_browsers_used": 1])

        let cleared = try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")])
        #expect(cleared == FlowScrubResult(connections: 1, compaction: .done))
        #expect(try await Self.rows(fixture.flows) == kept)
    }

    /// Everything that a day's work goes over: connections, minutes, hours, coverage, gaps, and what sessions keep.
    @Test func `the days' work on old connections leaves every app, however old`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 100).ended(at: 101)])
        try await Self.fill(fixture.flows)
        let kept = try await Self.rows(fixture.flows)
        for years in [0.0, 1, 2, 3] {
            try await fixture.runDay(at: (40 + years * 366) * Self.day)
            #expect(try await Self.rows(fixture.flows) == kept, "after \(years) years")
        }
        #expect(try await fixture.rows("SELECT rev FROM flow") == [], "the old connection went")
    }

    @Test func `deleting old vitals leaves every app, however old`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        try await Self.fill(flows)
        let kept = try await Self.rows(flows)
        let now = Int64(Made.time(0).timeIntervalSince1970) / 86400 * 86400
        try await flows.pool.write { connection in
            try connection.execute(sql: JobTests.insertSeries)
            for days in [Int64(1), 4000] {
                try connection.execute(
                    sql: "INSERT INTO metric_1h VALUES (1, ?, 1, 1, 1, 1, 1, 0, 0)",
                    arguments: [now - days * 86400]
                )
            }
            try connection.execute(
                sql: "UPDATE metric_progress SET retention_reference = ?, downsampled_through = ?",
                arguments: [now, now]
            )
        }
        let vitals = MetricsStore(database: flows.database, clock: ManualStoreClock(wall: Made.time(0)))
        _ = try await vitals.loadedProgress()
        try await vitals.retainIfDue(at: now)
        let hours = try await flows.pool.read { try Int64.fetchAll($0, sql: "SELECT start FROM metric_1h") }
        #expect(hours == [now - 86400], "the old hour went")
        #expect(try await Self.rows(flows) == kept)
    }
}
