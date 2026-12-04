// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import SightVitals
import Testing

/// A wrong wall clock, corrected within a day, loses no more than the recent minutes and what was written while it
/// was wrong (condition 1 of the M1-09 review).
struct ClockJumpTests {
    static let day: TimeInterval = 86400

    /// Three days of history, with retention and downsampling running.
    static func settled() async throws -> (StoreFixture, GeneratedProvider) {
        let fixture = try StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(2), interval: 30)
        try await fixture.simulate(provider, for: 3 * Self.day + 3 * 3600)
        return (fixture, provider)
    }

    @Test func `a clock set a year ahead and corrected within a day erases nothing`() async throws {
        let (fixture, provider) = try await Self.settled()
        let jump = fixture.clock.wall
        let coarse = try await fixture.dump("metric_15m") + fixture.dump("metric_1h")
        let sealed = try await fixture.dump("metric_1m")

        fixture.clock.setWall(jump.addingTimeInterval(365 * Self.day))
        try await fixture.simulate(provider, for: 20 * 3600)
        fixture.clock.setWall(jump.addingTimeInterval(20 * 3600))
        try await fixture.simulate(provider, for: 3600)

        let now = fixture.clock.wall.timeIntervalSince1970
        let coarseAfter = try await fixture.dump("metric_15m") + fixture.dump("metric_1h")
        #expect(Set(coarse).isSubset(of: Set(coarseAfter)), "no fifteen-minute or hourly row was deleted or changed")
        let keptSealed = try await fixture.dump("metric_1m", where: "start >= " + String(Int(now - 2 * Self.day)))
        let sealedStillDue = sealed.filter { row in keptSealed.contains(row) }
        #expect(!sealedStillDue.isEmpty)
        let range = DateInterval(start: Date(timeIntervalSince1970: now - 2 * Self.day + 3600), end: jump)
        let minutes = try await fixture.store.history(of: provider.metrics, in: range, resolution: .minute)
        #expect(
            minutes.values.allSatisfy { $0.buckets.allSatisfy { $0.summary != nil } },
            "the true minutes are all there"
        )
    }

    @Test func `a clock set a week back and corrected within a day loses at most the recent minutes`() async throws {
        let (fixture, provider) = try await Self.settled()
        let jump = fixture.clock.wall
        let sealedBoundary = (jump.timeIntervalSince1970 / 21600).rounded(.down) * 21600
        let coarse = try await fixture.dump("metric_15m") + fixture.dump("metric_1h")
        let sealed = try await fixture.dump(
            "metric_1m",
            where: "start >= " + String(Int(jump.timeIntervalSince1970 - Self.day))
        )

        fixture.clock.setWall(jump.addingTimeInterval(-7 * Self.day))
        try await fixture.simulate(provider, for: 20 * 3600)
        fixture.clock.setWall(jump.addingTimeInterval(20 * 3600))
        try await fixture.simulate(provider, for: 3600)

        let coarseAfter = try await fixture.dump("metric_15m") + fixture.dump("metric_1h")
        #expect(Set(coarse).isSubset(of: Set(coarseAfter)), "no fifteen-minute or hourly row was deleted or changed")
        let sealedAfter = try await fixture.dump("metric_1m")
        #expect(Set(sealed).isSubset(of: Set(sealedAfter)), "sealed minutes from before the jump are kept")
        let range = DateInterval(
            start: Date(timeIntervalSince1970: sealedBoundary - Self.day),
            end: Date(timeIntervalSince1970: sealedBoundary)
        )
        let minutes = try await fixture.store.history(of: provider.metrics, in: range, resolution: .minute)
        #expect(minutes.values.allSatisfy { $0.buckets.allSatisfy { $0.summary != nil } })
    }

    /// Minutes written while the clock was ahead carry future times. When those times really come, the real minutes
    /// replace them.
    @Test func `minutes written while the clock was ahead give way to the real ones when their time comes`(
    ) async throws {
        let (fixture, provider) = try await Self.settled()
        let jump = fixture.clock.wall
        let ahead = jump.addingTimeInterval(Self.day)
        fixture.clock.setWall(ahead)
        let wrong = GeneratedProvider(clock: fixture.clock, metrics: provider.metrics, interval: 30) { _, _ in
            .known(-1)
        }
        try await fixture.simulate(wrong, for: 7 * 3600)
        #expect(try await fixture.count("metric_1m") > 0)
        fixture.clock.setWall(jump.addingTimeInterval(7 * 3600))
        try await fixture.simulate(provider, for: Self.day + 3600)

        let range = DateInterval(start: ahead, duration: 7 * 3600)
        let minutes = try await fixture.store.history(of: provider.metrics, in: range, resolution: .minute)
        for history in minutes.values {
            #expect(
                history.buckets.allSatisfy { ($0.summary?.minimum ?? -1) >= 0 },
                "no minute from the wrong time is left"
            )
        }
    }
}
