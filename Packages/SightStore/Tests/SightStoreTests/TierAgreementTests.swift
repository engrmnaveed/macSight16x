// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// The tiers tell the same story: a minute is in one minute table only, and the same stretch reads as unknown at
/// every resolution.
struct TierAgreementTests {
    /// A reading of the minute before six o'clock arrives after the pull that sealed it. The next pull takes it, and
    /// writes the minute to the sealed table, where it is.
    @Test func `a late reading of a minute already sealed is written once, to the sealed table`() async throws {
        let fixture = try await StoreFixture(start: StoreFixture.at(5 * 3600 + 55 * 60))
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(
            source.metric,
            of: source.id,
            StoreFixture.points(from: 5 * 3600 + 55 * 60, to: 6 * 3600 + 180, every: 10)
        )
        try await IntakeTests.pullEveryMinute(fixture, until: 6 * 3600 + 10)
        #expect(try await fixture.count("metric_1m") > 0, "the pull at six sealed the minutes before it")
        await fixture.provider.record(source.metric, of: source.id, [
            MetricPoint(time: StoreFixture.at(6 * 3600 - 5), value: .known(-1)),
        ])
        try await IntakeTests.pullEveryMinute(fixture, until: 6 * 3600 + 70)

        let minute = Int64(StoreFixture.at(6 * 3600 - 60).timeIntervalSince1970)
        let counts = try await fixture.store.database.pool.read { connection in
            try (
                Int.fetchOne(connection, sql: "SELECT readings FROM metric_1m WHERE start = ?", arguments: [minute]),
                Int.fetchOne(
                    connection,
                    sql: "SELECT count(*) FROM metric_1m_recent WHERE start = ?",
                    arguments: [minute]
                )
            )
        }
        #expect(counts.0 == 7, "the sealed minute gained the late reading")
        #expect(counts.1 == 0, "and is not in the recent table too")
        let state = try await fixture.store.database.pool.read { connection in try CrashState(connection) }
        #expect(state.minutesInBothTables == 0)
        let history = try await IntakeTests.minuteHistory(fixture, source.metric, from: 6 * 3600 - 60, to: 6 * 3600)
        #expect(history.buckets.count == 1)
        #expect(history.buckets.first?.summary?.minimum == -1)
    }

    /// A source read once an hour, whose quiet minutes a gap reported afterwards covers for a quarter of an hour.
    /// That quarter is unknown at minute and at quarter-hour resolution alike, before its day is downsampled and
    /// after; the rest of the hour stays "no read due".
    @Test func `the same stretch is unknown at every resolution`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.disk
        let rule = SamplingRule(whileWatched: .seconds(60), otherwise: .seconds(3600))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        let hourly = stride(from: 5.0, to: 30 * 3600, by: 3600).map {
            MetricPoint(time: StoreFixture.at($0), value: .known($0))
        }
        await fixture.provider.record(source.metric, of: source.id, hourly)
        try await IntakeTests.pullEveryMinute(fixture, until: 3600 + 70)
        let gap = try #require(ObservationGap(
            from: StoreFixture.at(15 * 60),
            to: StoreFixture.at(30 * 60),
            reason: .fellBehind
        ))
        await fixture.provider.record(gap, of: source.id)
        try await IntakeTests.pullEveryMinute(fixture, until: 3600 + 130)

        try await Self.expectAgreement(fixture, source.metric)
        try await fixture.simulate(fixture.provider, for: 26 * 3600, pullEvery: 1800)
        let downsampled = try await fixture.count("metric_1h")
        #expect(downsampled > 0, "the first day is downsampled now")
        try await Self.expectAgreement(fixture, source.metric)
    }

    static func expectAgreement(_ fixture: StoreFixture, _ metric: MetricID) async throws {
        let hour = DateInterval(start: StoreFixture.midnight, duration: 3600)
        let read = try await fixture.store.history(of: [metric], in: hour, resolution: .minute)[metric]
        let minutes = try #require(read?.buckets.map(\.content))
        #expect(minutes[0].isSummary(coverage: 1))
        #expect(minutes[1 ..< 15].allSatisfy { $0 == .noReadDue })
        #expect(minutes[15 ..< 30].allSatisfy { $0 == .unknown(.notReported) })
        #expect(minutes[30 ..< 60].allSatisfy { $0 == .noReadDue })

        let quarters = try #require(
            try await fixture.store.history(of: [metric], in: hour, resolution: .quarterHour)[metric]?.buckets
        )
        #expect(quarters.map(\.content).dropFirst() == [.unknown(.notReported), .noReadDue, .noReadDue])
        #expect(quarters.first?.summary?.coverage == 1)

        let hours = try #require(
            try await fixture.store.history(of: [metric], in: hour, resolution: .hour)[metric]?.buckets
        )
        #expect(hours.first?.summary?.coverage == 1.0 / 16, "one known minute of the sixteen not quiet")
    }
}
