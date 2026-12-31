// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Testing

/// Reads while the wall clock and store time disagree (store.md §7).
struct SkewedReadTests {
    static let year: TimeInterval = 365 * 86400

    /// A skew that is no whole number of minutes, quarters or hours.
    static let awkwardSkew: TimeInterval = 11843.4

    /// Buckets read back on whole UTC minutes, quarters and hours whatever the skew: it is rounded to whole buckets of
    /// the resolution asked, so each value sits within half a bucket of its true time.
    @Test(arguments: HistoryResolution.allCases)
    func `buckets stay on whole minutes, quarters and hours under an awkward skew`(
        resolution: HistoryResolution
    ) async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(1), interval: 30)
        try await fixture.simulate(provider, for: 5 * 3600, pullEvery: 60)
        let range = DateInterval(start: StoreFixture.at(3600), end: StoreFixture.at(3 * 3600))
        let before = try await fixture.store.history(of: provider.metrics, in: range, resolution: resolution)

        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(Self.awkwardSkew))
        try await fixture.simulate(provider, for: 300, pullEvery: 60)
        let shift = (Self.awkwardSkew / resolution.interval).rounded() * resolution.interval
        #expect(abs(shift - Self.awkwardSkew) <= resolution.interval / 2)
        let shifted = DateInterval(start: range.start.addingTimeInterval(shift), duration: range.duration)
        let after = try await fixture.store.history(of: provider.metrics, in: shifted, resolution: resolution)

        let metric = try #require(provider.metrics.first)
        let old = try #require(before[metric])
        let new = try #require(after[metric])
        #expect(new.buckets.allSatisfy {
            $0.start.timeIntervalSince1970.truncatingRemainder(dividingBy: resolution.interval) == 0
        }, "on whole buckets")
        #expect(new.buckets.map(\.start) == old.buckets.map { $0.start.addingTimeInterval(shift) })
        #expect(new.buckets.map(\.content) == old.buckets.map(\.content), "the same values, a whole bucket on")
        #expect(old.buckets.allSatisfy { $0.summary != nil })
        let recorded = try #require(try await fixture.store.recordedThrough())
        #expect(new.recordedThrough == recorded, "the same as recordedThrough() at every resolution")
        #expect(recorded.timeIntervalSince1970.truncatingRemainder(dividingBy: 60) == 0, "on a whole minute")
    }

    /// At a jump, the readings since the last pull carry the old time and are dropped. That stretch reads as unknown
    /// at every resolution, never as minutes when no read was due.
    @Test func `the stretch dropped at a jump reads as unknown at every resolution`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.disk
        let rule = SamplingRule(whileWatched: .seconds(60), otherwise: .seconds(300))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 2160, every: 300))
        try await IntakeTests.pullEveryMinute(fixture, until: 2110)
        // At 2130 the clock jumps a year ahead. The reading at 2100 was seen at the last pull, so the minutes before
        // it are quiet, but its minute had not closed: it still carries the old time and is dropped. The sampler
        // stamps the readings after the jump with the new time.
        fixture.clock.advance(by: 20)
        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(Self.year))
        await fixture.provider.record(
            source.metric,
            of: source.id,
            StoreFixture.points(from: 2400 + Self.year, to: 3600 + Self.year, every: 300)
        )
        try await IntakeTests.pullEveryMinute(fixture, until: 3670 + Self.year)

        let range = DateInterval(start: StoreFixture.at(Self.year), end: StoreFixture.at(3600 + Self.year))
        for resolution in HistoryResolution.allCases {
            let history = try #require(try await fixture.store
                .history(of: [source.metric], in: range, resolution: resolution)[source.metric])
            let stretch = history.buckets.filter {
                let start = $0.start.timeIntervalSince(StoreFixture.at(Self.year))
                return start + resolution.interval > 2100 && start < 2400
            }
            #expect(!stretch.isEmpty)
            #expect(stretch.allSatisfy { $0.content != .noReadDue }, "\(resolution)")
            #expect(stretch.allSatisfy { ($0.summary?.coverage ?? 0) < 1 }, "\(resolution)")
            if resolution == .minute {
                #expect(stretch.allSatisfy { $0.content == .unknown(.notReported) })
            }
        }
    }

    /// After a jump the store takes nothing stamped before it (store.md §7). A gap handed back that ends before that
    /// floor is dropped, never turned around into a gap from its end to the floor; one that crosses the floor is
    /// taken from the floor on, and one after it as given.
    @Test func `after a jump, a gap that ends before the floor is dropped and no other is`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 2130, every: 5))
        try await IntakeTests.pullEveryMinute(fixture, until: 2110)
        fixture.clock.advance(by: 20)
        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(Self.year))
        let jump = fixture.clock.wall
        await fixture.provider.record(
            source.metric,
            of: source.id,
            StoreFixture.points(from: 2130 + Self.year, to: 3700 + Self.year, every: 5)
        )
        let before = try #require(ObservationGap(
            from: jump.addingTimeInterval(-600),
            to: jump.addingTimeInterval(-300),
            reason: .sourceFailed
        ))
        let across = try #require(ObservationGap(
            from: jump.addingTimeInterval(-30),
            to: jump.addingTimeInterval(200),
            reason: .sourceFailed
        ))
        let after = try #require(ObservationGap(
            from: jump.addingTimeInterval(400),
            to: jump.addingTimeInterval(410),
            reason: .sourceFailed
        ))
        await fixture.provider.handBackGapsBeforeSince()
        for gap in [before, across, after] {
            await fixture.provider.record(gap, of: source.id)
        }
        try await IntakeTests.pullEveryMinute(fixture, until: 3670 + Self.year)

        let floor = try #require(await fixture.store.continuityFrom)
        #expect(floor > before.to && floor < across.to)
        let range = DateInterval(start: jump.addingTimeInterval(-900), end: jump.addingTimeInterval(1500))
        let history = try #require(try await fixture.store
            .history(of: [source.metric], in: range, resolution: .minute)[source.metric])
        let clipped = try #require(ObservationGap(from: floor, to: across.to, reason: .sourceFailed))
        #expect(try history.gaps == [#require(RecordedGap(clipped)), #require(RecordedGap(after))])
    }
}
