// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// The opening is a resync from nothing: records as they stand, ended by the marker, and nothing after it earlier than
/// the latest moment it carried.
extension ConnectionStreamAuditTests {
    @Test func `an opening carries each connection's own last sighting in any order, and ends with the marker`() {
        let seen = Self.sampled(1, last: 5)
        // Its process was not read at the latest look: it keeps its older sighting.
        let aged = Self.sampled(2, last: 0)
        let events: [ConnectionEvent] = [
            .appeared(seen), .appeared(aged), .resynchronized, .ended(Self.gone(aged, at: 10)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `after the marker, nothing reports a moment before the latest the opening carried`() {
        let seen = Self.sampled(1, last: 5)
        let aged = Self.sampled(2, last: 0)
        let events: [ConnectionEvent] = [
            .appeared(seen),
            .appeared(aged),
            .resynchronized,
            .ended(Self.gone(aged, at: 3)),
        ]
        #expect(Self.rules(events) == [.timeWentBack(.eventBeforeEarlierEvent)])
    }

    @Test func `an opening that never ends with the marker is flagged at its first change`() {
        let flow = Self.flow(last: 0, received: 10)
        #expect(Self.rules([.appeared(flow), .updated(Self.flow(last: 5, received: 20))], Self.filter) == [
            .brokenResync(.changeInResync),
        ])
        #expect(Self.rules([.appeared(Self.sampled(1, last: 0)), Self.gap(0, 5)]) == [.brokenResync(.otherGapInResync)])
    }

    @Test func `an empty opening is the marker alone, and a second marker has no run to end`() {
        #expect(Self.rules([.resynchronized, .appeared(Self.sampled(1, first: 3, last: 3))]).isEmpty)
        #expect(Self.rules([.resynchronized, .resynchronized]) == [.brokenResync(.markerWithoutResync)])
    }

    @Test func `an opening holds nothing to end`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.ended(Self.gone(open, at: 5)), .resynchronized]) == [.notAppeared])
        #expect(Self.rules([.appeared(open), .appeared(open), .resynchronized]) == [.appearedTwice])
    }

    @Test func `a provider with exact times gives each record its own last sighting, and a later end keeps it`() {
        // The review's B1: the opening carries the flow's own last sighting, so its final record does not go back.
        let flow = Self.flow(last: 10, received: 10)
        let events: [ConnectionEvent] = [.appeared(flow), .resynchronized, .ended(Self.closed(flow, at: 30))]
        #expect(Self.rules(events, Self.filter).isEmpty)
    }
}
