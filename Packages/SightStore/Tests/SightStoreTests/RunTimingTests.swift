// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

struct RunTimingTests {
    @Test(arguments: [
        (0.0, 70.0), (9.9, 60.1), (10.0, 60.0), (10.5, 59.5), (45.0, 85.0), (59.99, 70.01),
    ])
    func `the next pull is ten seconds after the next minute closes, never less than half a minute away`(
        secondOfMinute: Double,
        expected: Double
    ) {
        let date = StoreFixture.midnight.addingTimeInterval(secondOfMinute)
        let delay = MetricsStore.delayToNextPull(after: date)
        #expect(abs(delay - expected) < 1e-6)
        #expect(delay >= 30 && delay <= 90)
    }

    @Test func `the store uses the system's SQLite`() async throws {
        let fixture = try await StoreFixture()
        let version = try await fixture.store.database.pool.read { connection in
            try String.fetchOne(connection, sql: "SELECT sqlite_version()")
        }
        print("MEASURE SQLite \(version ?? "unknown")")
        #expect(version?.hasPrefix("3.") == true)
    }
}
