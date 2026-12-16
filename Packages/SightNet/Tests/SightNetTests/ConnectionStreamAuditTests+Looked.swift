// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// The event that says a look completed (M2-00's seventh part, its fix round): its moment never goes back, it follows
/// every event of its look, a run restates the latest one as its last event before the marker, and a provider with
/// exact times never sends one; each rule kept by one stream and broken by another.
extension ConnectionStreamAuditTests {
    static func looked(_ seconds: TimeInterval) -> ConnectionEvent {
        .lookedAt(at(seconds))
    }

    @Test func `a sampled stream that says each look completed after its events breaks no rule`() {
        let first = Self.sampled(1, last: 0)
        let second = Self.sampled(2, first: 5, last: 5)
        let events: [ConnectionEvent] = [
            .appeared(first), Self.looked(0), .resynchronized,
            .appeared(second), Self.looked(5),
            // A round between looks sends no look of its own.
            .appeared(Self.sampled(3, first: 7, last: 7)),
            // The next look's gap starts at the look before, which may be the latest look.
            Self.gap(7, 12, .fellBehind), .ended(Self.gone(second, at: 12)), Self.looked(12),
            // A connection no longer sighted carries a sighting of an earlier look.
            .updated(Self.sampled(1, last: 12, sighted: false)), Self.looked(17),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `a provider with exact times sends no look`() {
        let flow = Self.flow(last: 0, received: 0)
        #expect(Self.rules([.appeared(flow), .resynchronized, Self.looked(1)], Self.filter) == [
            .looked(.withoutLooks),
        ])
        #expect(Self.rules([.appeared(flow), Self.looked(0), .resynchronized], Self.filter) == [
            .looked(.withoutLooks),
        ])
    }

    @Test func `a look's moment never goes back, behind an event or a gap's end`() {
        #expect(Self.rules([.resynchronized, .appeared(Self.sampled(1, first: 10, last: 10)), Self.looked(5)]) == [
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
        #expect(Self.rules([.resynchronized, Self.gap(0, 10), Self.looked(5)]) == [.timeWentBack(.eventBeforeGapEnd)])
        #expect(Self.rules([.resynchronized, Self.looked(10), Self.looked(5)]) == [
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
    }

    @Test func `nothing of a look comes after the event that says it completed`() {
        let open = Self.sampled(1, first: 5, last: 5)
        let cases: [[ConnectionEvent]] = [
            [.resynchronized, .appeared(open), Self.looked(5), .appeared(Self.sampled(2, first: 5, last: 5))],
            [.resynchronized, .appeared(open), Self.looked(5), .ended(Self.gone(open, at: 5))],
            [.resynchronized, .appeared(open), Self.looked(5), Self.looked(5)],
            [.resynchronized, Self.looked(0), .appeared(Self.sampled(1, last: 0))],
        ]
        for events in cases {
            #expect(Self.rules(events) == [.looked(.eventOfItsLookAfterIt)])
        }
        // A gap that starts at a look is the next look's, not of that look.
        #expect(Self.rules([.resynchronized, Self.gap(0, 5), Self.looked(5), Self.gap(5, 10, .fellBehind)]).isEmpty)
    }

    @Test func `an opening and a resync restate the latest look as their last event before the marker`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), Self.looked(0), .resynchronized]).isEmpty)
        #expect(Self.rules([Self.looked(0), .appeared(open), .resynchronized]) == [.looked(.notLastInRun)])
        #expect(Self.rules([.appeared(open), Self.looked(0), Self.looked(0), .resynchronized]) == [
            .looked(.notLastInRun),
        ])
        let resync: [ConnectionEvent] = [
            .appeared(open), Self.looked(0), .resynchronized, Self.fellBehind(0, 10),
            .appeared(Self.sampled(1, last: 10)), Self.looked(10), .resynchronized,
        ]
        #expect(Self.rules(resync).isEmpty)
        // A resync's latest look is no later than the moment it describes.
        let late: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .appeared(Self.sampled(1, last: 10)),
            Self.looked(12), .resynchronized,
        ]
        #expect(Self.rules(late) == [.brokenResync(.momentAfterResync)])
        // Falling behind again voids the run, its restated look with it.
        let voided: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), Self.looked(10), Self.fellBehind(10, 20),
            .appeared(Self.sampled(1, last: 20)), Self.looked(20), .resynchronized,
        ]
        #expect(Self.rules(voided).isEmpty)
        // After the run, nothing of the look it restated comes.
        #expect(Self.rules(resync + [.appeared(Self.sampled(2, first: 10, last: 10))]) == [
            .looked(.eventOfItsLookAfterIt),
        ])
    }
}
