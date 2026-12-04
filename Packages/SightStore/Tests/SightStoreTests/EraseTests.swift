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
        let fixture = try StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(30), interval: 10)
        try await fixture.simulate(provider, for: 2 * 86400)
        let before = try Self.size(fixture.databaseURL)
        #expect(try await fixture.count("metric_15m") > 0)

        try await fixture.store.eraseAll()

        for table in ["metric_series", "metric_1m_recent", "metric_1m", "metric_15m", "metric_1h", "metric_gap"] {
            #expect(try await fixture.count(table) == 0, "\(table)")
        }
        #expect(try await fixture.count("metric_clock_checkpoint") == 0)
        #expect(try await fixture.store.recordedThrough() == nil)
        let after = try Self.size(fixture.databaseURL)
        #expect(after < before / 10, "the file shrank from \(before) to \(after) bytes")

        try await fixture.simulate(provider, for: 600)
        #expect(try await fixture.count("metric_1m_recent") > 0, "the store keeps working after an erase")
    }
}
