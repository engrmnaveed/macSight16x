// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

struct HistoryQueryTests {
    static let day: TimeInterval = 86400

    @Test func `a range across the downsampled boundary counts every bucket once`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(1), interval: 20)
        try await fixture.simulate(provider, for: 2 * Self.day + 3 * 3600)
        let downsampled = try await fixture.store.database.pool.read { connection in
            try Int64.fetchOne(connection, sql: "SELECT downsampled_through FROM metric_progress")
        }
        let boundary = try #require(downsampled)
        #expect(boundary == Int64(StoreFixture.at(2 * Self.day).timeIntervalSince1970))

        let metric = provider.metrics[0]
        let range = DateInterval(
            start: StoreFixture.at(Self.day + 12 * 3600),
            end: StoreFixture.at(2 * Self.day + 3 * 3600)
        )
        let quarters = try #require(try await fixture.store
            .history(of: [metric], in: range, resolution: .quarterHour)[metric])
        let hours = try #require(try await fixture.store.history(of: [metric], in: range, resolution: .hour)[metric])
        #expect(quarters.buckets.count == 15 * 4)
        #expect(hours.buckets.count == 15)
        #expect(Set(quarters.buckets.map(\.start)).count == quarters.buckets.count)
        #expect(quarters.buckets.allSatisfy { $0.summary != nil })
        for (index, hour) in hours.buckets.enumerated() {
            let parts = quarters.buckets[index * 4 ..< index * 4 + 4].compactMap(\.summary)
            let summary = try #require(hour.summary)
            #expect(parts.count == 4)
            #expect(summary.minimum == parts.map(\.minimum).min())
            #expect(summary.maximum == parts.map(\.maximum).max())
            #expect(summary.last == parts.last?.last)
        }
    }

    @Test func `a metric with no history gets a full grid of unknown buckets, never zeros`() async throws {
        let fixture = try await StoreFixture()
        let range = DateInterval(start: StoreFixture.midnight, duration: 3600)
        let metric = MetricID("memory.used")
        let history = try #require(try await fixture.store
            .history(of: [metric], in: range, resolution: .minute)[metric])
        #expect(history.buckets.count == 60)
        #expect(history.buckets.allSatisfy { $0.content == .unknown(.notReported) })
        #expect(history.recordedThrough == nil)
    }

    @Test func `a range with more buckets than one read returns is refused`() async throws {
        let fixture = try await StoreFixture()
        let range = DateInterval(start: StoreFixture.midnight, duration: 365 * Self.day)
        await #expect(throws: HistoryReadError.rangeTooLarge(buckets: 525_600, limit: 10000)) {
            try await fixture.store.history(of: [MetricID("memory.used")], in: range, resolution: .minute)
        }
        let hours = try await fixture.store.history(of: [MetricID("memory.used")], in: range, resolution: .hour)
        #expect(hours.first?.value.buckets.count == 8760)
    }

    @Test func `the store reads as a history provider without knowing it is a store`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(2), interval: 10)
        try await fixture.simulate(provider, for: 1800)
        let history: any VitalsHistoryProvider = fixture.store
        let range = DateInterval(start: StoreFixture.midnight, duration: 1800)
        let read = try await history.history(of: provider.metrics, in: range, resolution: .minute)
        #expect(read.count == 2)
        #expect(read.values.allSatisfy { $0.buckets.count == 30 && $0.buckets.allSatisfy { $0.summary != nil } })
    }
}
