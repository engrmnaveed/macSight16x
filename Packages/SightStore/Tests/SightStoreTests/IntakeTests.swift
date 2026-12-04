// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Testing

struct IntakeTests {
    static func minuteHistory(
        _ fixture: StoreFixture,
        _ metric: MetricID,
        from start: TimeInterval,
        to end: TimeInterval
    ) async throws -> RecordedHistory {
        let range = DateInterval(start: StoreFixture.at(start), end: StoreFixture.at(end))
        return try #require(try await fixture.store.history(of: [metric], in: range, resolution: .minute)[metric])
    }

    /// Pulls once a minute, ten seconds after each minute closes, until the clock reaches `end`.
    static func pullEveryMinute(_ fixture: StoreFixture, until end: TimeInterval) async throws {
        while fixture.clock.wall < StoreFixture.at(end) {
            let next = (fixture.clock.wall.timeIntervalSince(StoreFixture.midnight) / 60).rounded(.down) * 60 + 70
            fixture.clock.advance(by: next - fixture.clock.wall.timeIntervalSince(StoreFixture.midnight))
            try await fixture.store.pull(from: fixture.provider)
        }
    }

    @Test func `each closed minute becomes one bucket with its readings summed up`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 300, every: 5))
        fixture.clock.advance(by: 190)
        try await fixture.store.pull(from: fixture.provider)

        let history = try await Self.minuteHistory(fixture, source.metric, from: 0, to: 240)
        #expect(history.buckets.map(\.start) == [0, 60, 120, 180].map(StoreFixture.at))
        #expect(history.buckets[0].content == .summary(BucketSummary(
            average: 27.5, minimum: 0, maximum: 55, last: 55, coverage: 1
        )))
        #expect(history.buckets[2].summary?.average == 147.5)
        #expect(history.buckets[3].content == .unknown(.notReported), "the minute in progress is not written")
        #expect(history.recordedThrough == StoreFixture.at(180))
    }

    @Test func `unknown readings are counted and a minute with no known reading is unknown, never zero`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        let points = StoreFixture.points(from: 0, to: 120, every: 5) { seconds in
            seconds < 60 && Int(seconds) % 10 == 0 ? .known(4) : .unknown(.notReported)
        }
        await fixture.provider.record(source.metric, of: source.id, points)
        fixture.clock.advance(by: 130)
        try await fixture.store.pull(from: fixture.provider)

        let history = try await Self.minuteHistory(fixture, source.metric, from: 0, to: 120)
        #expect(history.buckets[0].content == .summary(BucketSummary(
            average: 4, minimum: 4, maximum: 4, last: 4, coverage: 0.5
        )))
        #expect(history.buckets[1].content == .unknown(.notReported))
    }

    /// A source on a 60-second rule reads about once a minute. Its reads carry the wall-clock time they began, and
    /// slots are counted from when the sampler started, so they can sit right at the minute's edge and land on
    /// either side of it. Every minute is then either read or quiet, never unknown.
    @Test func `a source read once a minute near the minute's edge fills every minute`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.disk
        let rule = SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        let jitters = [0.08, 0.01, 0.09, 0.02, 0.07, 0.03, 0.06, 0.04, 0.11, 0.0]
        let points = (0 ..< 62).map { slot in
            let time = 59.95 + Double(slot * 60) + jitters[slot % jitters.count]
            return MetricPoint(time: StoreFixture.at(time), value: .known(Double(slot)))
        }
        await fixture.provider.record(source.metric, of: source.id, points)
        try await Self.pullEveryMinute(fixture, until: 3720)

        let history = try await Self.minuteHistory(fixture, source.metric, from: 60, to: 3660)
        let quiet = history.buckets.count(where: { $0.content == .noReadDue })
        let read = history.buckets.count(where: { $0.summary != nil })
        #expect(history.buckets.count == 60)
        #expect(quiet + read == 60, "no minute is unknown")
        #expect(quiet >= 10, "the edge was crossed, so some minutes had no read")
        #expect(history.buckets.contains { $0.summary?.coverage == 1 && $0.content != .noReadDue })
    }

    /// A long stretch in which a source was simply not read stays unknown: a chart must not draw a line across it.
    @Test func `a source read only while watched and left unwatched for ten minutes is unknown for that stretch`(
    ) async throws {
        let fixture = try StoreFixture()
        let source = TestSource.cpu
        let rule = SamplingRule(whileWatched: .seconds(1), otherwise: nil)
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 300, every: 1))
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 900, to: 1200, every: 1))
        try await Self.pullEveryMinute(fixture, until: 1260)

        let history = try await Self.minuteHistory(fixture, source.metric, from: 0, to: 1200)
        let contents = history.buckets.map(\.content)
        #expect(contents[0 ..< 5].allSatisfy {
            if case .summary = $0 {
                true
            } else {
                false
            }
        })
        #expect(contents[5 ..< 15].allSatisfy { $0 == .unknown(.notReported) })
        #expect(contents[15 ..< 20].allSatisfy {
            if case .summary = $0 {
                true
            } else {
                false
            }
        })
    }

    @Test func `a quiet minute with a gap of its source in it is unknown`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.disk
        let rule = SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, [
            MetricPoint(time: StoreFixture.at(59), value: .known(1)),
            MetricPoint(time: StoreFixture.at(121), value: .known(2)),
        ])
        await fixture.provider.record(
            ObservationGap(from: StoreFixture.at(90), to: StoreFixture.at(90), reason: .sourceFailed),
            of: source.id
        )
        try await Self.pullEveryMinute(fixture, until: 190)
        let history = try await Self.minuteHistory(fixture, source.metric, from: 0, to: 180)
        #expect(history.buckets[1].content == .unknown(.notReported))
        #expect(history.gaps == [ObservationGap(
            from: StoreFixture.at(90),
            to: StoreFixture.at(121),
            reason: .sourceFailed
        )])
    }

    /// A read that finished after the pull of its minute is taken at the next pull, which reads that minute again
    /// and rewrites it because it gained a reading. One that finishes later still stays out.
    @Test func `a late reading is taken by the next pull and no later one`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        let early = StoreFixture.points(from: 0, to: 60, every: 10)
        await fixture.provider.record(source.metric, of: source.id, early)
        fixture.clock.advance(by: 70)
        try await fixture.store.pull(from: fixture.provider)
        #expect(try await Self.minuteHistory(fixture, source.metric, from: 0, to: 60).buckets[0].summary?.maximum == 50)

        await fixture.provider.record(
            source.metric,
            of: source.id,
            [MetricPoint(time: StoreFixture.at(55), value: .known(99))]
        )
        fixture.clock.advance(by: 60)
        try await fixture.store.pull(from: fixture.provider)
        #expect(try await Self.minuteHistory(fixture, source.metric, from: 0, to: 60).buckets[0].summary?.maximum == 99)

        await fixture.provider.record(
            source.metric,
            of: source.id,
            [MetricPoint(time: StoreFixture.at(56), value: .known(500))]
        )
        fixture.clock.advance(by: 60)
        try await fixture.store.pull(from: fixture.provider)
        #expect(try await Self.minuteHistory(fixture, source.metric, from: 0, to: 60).buckets[0].summary?.maximum == 99)
    }

    @Test func `the time since the last launch's last minute is a gap`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 120, every: 5))
        fixture.clock.advance(by: 130)
        try await fixture.store.pull(from: fixture.provider)
        await fixture.store.close()

        fixture.clock.advance(by: 600)
        await fixture.provider.forgetPoints()
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 700, to: 800, every: 5))
        let relaunched = try fixture.reopened()
        fixture.clock.advance(by: 80)
        try await relaunched.pull(from: fixture.provider)

        let range = DateInterval(start: StoreFixture.midnight, end: StoreFixture.at(780))
        let history = try #require(try await relaunched
            .history(of: [source.metric], in: range, resolution: .minute)[source.metric])
        #expect(history.gaps == [ObservationGap(
            from: StoreFixture.at(120),
            to: StoreFixture.at(700),
            reason: .notRunning
        )])
        #expect(history.buckets[0 ..< 2].allSatisfy { $0.summary != nil })
        #expect(history.buckets[2 ..< 11].allSatisfy { $0.content == .unknown(.notReported) })
        #expect(history.buckets[11 ..< 13].allSatisfy { $0.summary != nil })
    }

    @Test func `minutes the store could not take while the sampler held them are a gap`() async throws {
        let fixture = try StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 9000, every: 5))
        fixture.clock.advance(by: 70)
        try await fixture.store.pull(from: fixture.provider)
        fixture.clock.advance(by: 7200)
        try await fixture.store.pull(from: fixture.provider)

        let range = DateInterval(start: StoreFixture.midnight, end: StoreFixture.at(7260))
        let history = try #require(try await fixture.store
            .history(of: [source.metric], in: range, resolution: .minute)[source.metric])
        let ringStart = StoreFixture.at(7260 - 3540)
        #expect(history.gaps == [ObservationGap(from: StoreFixture.at(60), to: ringStart, reason: .fellBehind)])
        #expect(history.buckets.first { $0.start == ringStart }?.summary != nil)
        #expect(history.buckets.first { $0.start == ringStart.addingTimeInterval(-60) }?
            .content == .unknown(.notReported))
    }

    @Test func `observed instance names are stored and read back exactly`() async throws {
        let fixture = try StoreFixture()
        let source = MetricSourceID("network")
        let names = [
            "made-up'; DROP TABLE metric_series; --",
            "made-up \"quoted\" \u{202E}reversed",
            "made-up 🛰️ name",
            String(repeating: "made-up-long-", count: 400),
        ]
        let metrics = names.map { MetricID("network.received", instance: .named(ObservedString($0))) }
        await fixture.provider.setCapabilities(
            SourceCapabilities(coverage: ["network.received": .exact], rule: .standard),
            of: source
        )
        for (offset, metric) in metrics.enumerated() {
            await fixture.provider.record(metric, of: source, StoreFixture.points(from: 0, to: 60, every: 5) { _ in
                .known(Double(offset))
            })
        }
        fixture.clock.advance(by: 70)
        try await fixture.store.pull(from: fixture.provider)

        let stored = try await fixture.store.metrics(named: "network.received")
        #expect(Set(stored) == Set(metrics))
        #expect(metrics.last
            .map {
                if case let .named(name)? = $0.instance {
                    name.isTruncated
                } else {
                    false
                }
            } == true)
        let range = DateInterval(start: StoreFixture.midnight, duration: 60)
        let histories = try await fixture.store.history(of: metrics, in: range, resolution: .minute)
        for (offset, metric) in metrics.enumerated() {
            #expect(histories[metric]?.buckets.first?.summary?.average == Double(offset))
        }
        #expect(try await fixture.count("metric_series") == names.count)
    }

    @Test func `what the intake remembers of a metric that went away is let go after two hours`() async throws {
        let fixture = try StoreFixture()
        let source = MetricSourceID("network")
        let gone = MetricID("network.received", instance: .named(ObservedString("made-up-gone")))
        let kept = MetricID("network.received", instance: .named(ObservedString("made-up-kept")))
        await fixture.provider.setCapabilities(
            SourceCapabilities(coverage: ["network.received": .exact], rule: .standard),
            of: source
        )
        await fixture.provider.record(gone, of: source, StoreFixture.points(from: 0, to: 60, every: 5))
        await fixture.provider.record(kept, of: source, StoreFixture.points(from: 0, to: 4 * 3600, every: 5))
        try await Self.pullEveryMinute(fixture, until: 3 * 3600)
        let memory = await fixture.store.memory
        #expect(memory.lastPoint[kept] != nil)
        #expect(memory.lastPoint[gone] == nil)
        #expect(memory.written[gone] == nil)
        #expect(memory.seen[source]?[gone] == nil)
    }
}
