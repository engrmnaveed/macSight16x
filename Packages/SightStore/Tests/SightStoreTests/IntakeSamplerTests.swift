// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// The store against what the sampler gives it: gaps as long as the slots they stand for, and every metric of a
/// source that has points in the last hour.
struct IntakeSamplerTests {
    /// A gap covers the slots it stands for. One that lies between two reads makes the quiet minute between them
    /// unknown; one that ends where the next read begins is not between the reads.
    @Test func `a gap between two reads makes the minute between them unknown`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.disk
        let rule = SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, [
            MetricPoint(time: StoreFixture.at(59), value: .known(1)),
            MetricPoint(time: StoreFixture.at(121), value: .known(2)),
        ])
        let gap = try #require(ObservationGap(
            from: StoreFixture.at(90),
            to: StoreFixture.at(100),
            reason: .sourceFailed
        ))
        await fixture.provider.record(gap, of: source.id)
        try await IntakeTests.pullEveryMinute(fixture, until: 190)
        let history = try await IntakeTests.minuteHistory(fixture, source.metric, from: 0, to: 180)
        #expect(history.buckets[1].content == .unknown(.notReported))
        #expect(try history.gaps == [#require(RecordedGap(gap))], "the store keeps the gap as the sampler gave it")
    }

    /// A failed read on a 60-second rule: its gap runs from its slot to the start of the next, where the next read
    /// begins. The minute the failed read stood for is unknown, and so is the quiet minute after the next read: a gap
    /// that only touches a read still breaks a quiet run.
    @Test func `a gap that only touches a read still breaks a quiet run`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.disk
        let rule = SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, [59.95, 179.95, 240.03, 299.96, 360.02].map {
            MetricPoint(time: StoreFixture.at($0), value: .known($0))
        })
        let gap = try #require(ObservationGap(
            from: StoreFixture.at(119.95),
            to: StoreFixture.at(179.95),
            reason: .sourceFailed
        ))
        await fixture.provider.record(gap, of: source.id)
        try await IntakeTests.pullEveryMinute(fixture, until: 430)
        let history = try await IntakeTests.minuteHistory(fixture, source.metric, from: 0, to: 360)
        let contents = history.buckets.map(\.content)
        #expect(contents[1] == .unknown(.notReported), "the minute of the failed read")
        #expect(contents[2].isSummary(coverage: 1))
        #expect(contents[3] == .unknown(.notReported), "the gap touches the read at 179.95")
        #expect(contents[4].isSummary(coverage: 1))
        #expect(contents[5] == .noReadDue, "no gap near 299.96 and 360.02")
    }

    /// The store keeps a gap exactly as the sampler gives it, however many pulls read it again.
    @Test func `a failed read's gap still ends where the sampler says after thirty minutes of pulls`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        let points = StoreFixture.points(from: 0, to: 1900, every: 5).filter { $0.time != StoreFixture.at(65) }
        await fixture.provider.record(source.metric, of: source.id, points)
        let gap = try #require(ObservationGap(
            from: StoreFixture.at(65),
            to: StoreFixture.at(70),
            reason: .sourceFailed
        ))
        await fixture.provider.record(gap, of: source.id)
        try await IntakeTests.pullEveryMinute(fixture, until: 1860)
        let history = try await IntakeTests.minuteHistory(fixture, source.metric, from: 0, to: 1800)
        #expect(try history.gaps == [#require(RecordedGap(gap))])
        #expect(try await fixture.dump("metric_gap").count == 1)
    }

    /// A metric that had points only between two pulls is not in the source's newest sample at the second pull,
    /// but the sampler still lists it, so the store keeps its minute.
    @Test func `a metric that appeared and went away between two pulls is stored`() async throws {
        let fixture = try await StoreFixture()
        let source = MetricSourceID("network")
        let steady = MetricID("network.received", instance: .named(ObservedString("made-up-steady")))
        let brief = MetricID("network.received", instance: .named(ObservedString("made-up-brief")))
        await fixture.provider.setCapabilities(
            SourceCapabilities(coverage: ["network.received": .exact], rule: .standard),
            of: source
        )
        await fixture.provider.record(steady, of: source, StoreFixture.points(from: 0, to: 200, every: 5))
        await fixture.provider.record(brief, of: source, StoreFixture.points(from: 75, to: 110, every: 5))
        fixture.clock.advance(by: 70)
        try await fixture.store.pull(from: fixture.provider)
        fixture.clock.advance(by: 60)
        #expect(await fixture.provider.latestSample(of: source)?.readings[brief] == nil)
        try await fixture.store.pull(from: fixture.provider)
        let range = DateInterval(start: StoreFixture.at(60), duration: 60)
        let history = try await fixture.store.history(of: [brief], in: range, resolution: .minute)
        #expect(history[brief]?.buckets.first?.summary?.average == 90)
    }
}
