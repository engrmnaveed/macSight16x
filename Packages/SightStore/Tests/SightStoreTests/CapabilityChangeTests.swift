// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// A source's capabilities change during a run, as a source that asks to be asked again makes them (M1-20 part b).
/// The sampler keeps listing the source and its metrics, and keeps their points and gaps for the hour; the store reads
/// them the same way (store.md §9).
struct CapabilityChangeTests {
    static let other = MetricID("cpu.system.share")
    static let both = SourceCapabilities(
        coverage: [TestSource.cpu.metric.name: .exact, other.name: .exact],
        rule: SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(10))
    )

    /// One metric read every ten seconds for twenty minutes, a second from minute ten, and a failed read at 900 s.
    static func record(_ fixture: StoreFixture) async {
        let cpu = TestSource.cpu
        let first = StoreFixture.points(from: 0, to: 1200, every: 10).filter { $0.time != StoreFixture.at(900) }
        await fixture.provider.record(cpu.metric, of: cpu.id, first)
        await fixture.provider.record(Self.other, of: cpu.id, StoreFixture.points(from: 600, to: 1200, every: 10))
        let gap = ObservationGap(from: StoreFixture.at(900), to: StoreFixture.at(910), reason: .sourceFailed)!
        await fixture.provider.record(gap, of: cpu.id)
    }

    @Test func `points and gaps are stored the same through a change of capabilities`() async throws {
        let cpu = TestSource.cpu
        let steady = try await StoreFixture()
        await steady.provider.setCapabilities(Self.both, of: cpu.id)
        await Self.record(steady)
        try await IntakeTests.pullEveryMinute(steady, until: 1330)

        // The same readings, while the table first covers one metric with a slower rule, then both metrics, then
        // says the source cannot be read.
        let changing = try await StoreFixture()
        let slower = SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60))
        await changing.provider.setCapabilities(cpu.capabilities(slower), of: cpu.id)
        await Self.record(changing)
        try await IntakeTests.pullEveryMinute(changing, until: 610)
        await changing.provider.setCapabilities(Self.both, of: cpu.id)
        try await IntakeTests.pullEveryMinute(changing, until: 1210)
        await changing.provider.setCapabilities(.unavailable(.interfaceMissing), of: cpu.id)
        try await IntakeTests.pullEveryMinute(changing, until: 1330)

        for table in ["metric_series", "metric_1m_recent", "metric_gap"] {
            let expected = try await steady.dump(table)
            #expect(try await changing.dump(table) == expected, "\(table)")
        }
        #expect(try await changing.count("metric_1m_recent") == 30, "twenty minutes of one metric, ten of the other")
    }

    /// The store judges whether two reads followed each other by the rule the source has at the pull. When a rule
    /// gets shorter between two reads, the minutes between them read as unknown, though no read was due: the store
    /// errs toward unknown, never toward a quiet minute that missed a read.
    @Test func `minutes across a rule that got shorter read as unknown`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.disk
        let slow = SamplingRule(whileWatched: .seconds(60), otherwise: .seconds(300))
        await fixture.provider.setCapabilities(source.capabilities(slow), of: source.id)
        let read: (TimeInterval) -> MetricPoint = { MetricPoint(time: StoreFixture.at($0), value: .known($0)) }
        await fixture.provider.record(source.metric, of: source.id, [0, 300].map(read))
        try await IntakeTests.pullEveryMinute(fixture, until: 370)
        // At 400 s the source asks for a read every minute; the sampler reads it at 420 s and every minute after.
        let fast = SamplingRule(whileWatched: .seconds(60), otherwise: .seconds(60))
        await fixture.provider.setCapabilities(source.capabilities(fast), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, [420, 480, 540, 600, 660].map(read))
        try await IntakeTests.pullEveryMinute(fixture, until: 730)

        let buckets = try await IntakeTests.minuteHistory(fixture, source.metric, from: 0, to: 720).buckets
        #expect(buckets[1 ... 4].allSatisfy { $0.content == .noReadDue }, "judged under the slower rule")
        #expect(buckets[6].content == .unknown(.notReported), "the minute before the first read under the shorter rule")
        #expect(buckets[7 ... 11].allSatisfy { $0.summary != nil })
    }
}
