// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What counts as activity.
extension ActorsTodayTests {
    @Test func `opening, closing and carrying more are activity, and a later sighting alone is not`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let id = ConnectionID()
        func record(
            _ sent: Observed<ByteCounts>,
            seen: Double,
            end: Double? = nil
        ) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id, subject: app, destination: place, bytes: sent, firstSeen: 10, lastSeen: seen, end: end
            ))
        }
        let opened = try record(Self.bytes(0), seen: 10)
        #expect(try Self.only([opened]).latestActivity == Clock.at(10))
        let quiet = try [opened, record(Self.bytes(0), seen: 50)]
        #expect(try Self.only(quiet).latestActivity == Clock.at(10))
        let busy = try quiet + [record(Self.bytes(70), seen: 80)]
        #expect(try Self.only(busy).latestActivity == Clock.at(80))
        let quietAgain = try busy + [record(.unknown(.notReported), seen: 90), record(Self.bytes(70), seen: 95)]
        #expect(try Self.only(quietAgain).latestActivity == Clock.at(80))
        let closed = try quietAgain + [record(Self.bytes(70), seen: 100, end: 120)]
        #expect(try Self.only(closed).latestActivity == Clock.at(120))
        // Seen for the first time when it had already carried something: it moved no later than this sighting.
        #expect(try Self.only([record(Self.bytes(5), seen: 60)]).latestActivity == Clock.at(60))
        // All of it was seen as it happened, with no gap between.
        for inputs in [[opened], quiet, busy, quietAgain, closed] {
            #expect(try Self.only(inputs).latestSeen == Self.only(inputs).latestActivity)
        }
    }

    @Test func `the latest gap's end is of either stream`() throws {
        #expect(ActorsToday([Marks.watermark(0)]).latestGapEnd == nil)
        let gaps = try [Marks.gap(0, 50), Marks.gap(60, 70, stream: .processes), Marks.gap(10, 20)]
        #expect(ActorsToday(gaps).latestGapEnd == Clock.at(70))
    }
}
