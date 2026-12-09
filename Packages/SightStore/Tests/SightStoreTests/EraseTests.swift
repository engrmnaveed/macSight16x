// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import SightVitals
import Testing

struct EraseTests {
    static func size(_ url: URL) throws -> Int {
        let path = url.path(percentEncoded: false)
        return try [path, path + "-wal"].reduce(0) { total, file in
            guard FileManager.default.fileExists(atPath: file) else { return total }
            let attributes = try FileManager.default.attributesOfItem(atPath: file)
            return total + ((attributes[.size] as? Int) ?? 0)
        }
    }

    @Test func `erasing deletes every vitals row and shrinks the file`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(30), interval: 10)
        try await fixture.simulate(provider, for: 2 * 86400)
        let before = try Self.size(fixture.databaseURL)
        #expect(try await fixture.count("metric_15m") > 0)

        let result = try await fixture.store.eraseAll()
        #expect(result == .erased)

        for table in ["metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap"] {
            #expect(try await fixture.count(table) == 0, "\(table)")
        }
        #expect(try await fixture.store.recordedThrough() == StoreFixture.at(2 * 86400))
        let after = try Self.size(fixture.databaseURL)
        #expect(after < before / 10, "the file shrank from \(before) to \(after) bytes")

        try await fixture.simulate(provider, for: 600)
        #expect(try await fixture.count("metric_1m_recent") == 30 * 10, "only the ten minutes since the erase")
        let oldest = try await fixture.store.database.pool.read { connection in
            try Int64.fetchOne(connection, sql: "SELECT min(start) FROM metric_1m_recent")
        }
        #expect(oldest == Int64(StoreFixture.at(2 * 86400).timeIntervalSince1970), "nothing from before came back")
    }

    /// Another connection that holds a read open keeps the WAL from being emptied. Erasing still deletes every row,
    /// and says that old pages may remain.
    @Test func `erasing while a reader holds a snapshot says old pages may remain`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(5), interval: 10)
        try await fixture.simulate(provider, for: 3600)
        let reader = try DatabasePool(path: fixture.databaseURL.path(percentEncoded: false))
        var snapshot: DatabaseSnapshot? = try reader.makeSnapshot()
        _ = try await snapshot?.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM metric_1m_recent") }

        let result = try await fixture.store.eraseAll()
        #expect(result == .oldPagesMayRemain)
        for table in ["metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap"] {
            #expect(try await fixture.count(table) == 0, "\(table)")
        }
        snapshot = nil
        try reader.close()
    }
}
