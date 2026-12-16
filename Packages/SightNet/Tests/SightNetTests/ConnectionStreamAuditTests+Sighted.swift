// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// Whether a connection is still sighted (M2-00's seventh part): present exactly when the provider looks at intervals,
/// true when a connection is first reported outside a run, sent when it changes, restated as it stands in a run; each
/// rule kept by one stream and broken by another.
extension ConnectionStreamAuditTests {
    /// The sampled connection `number`, last seen at `last`, sighted or not.
    static func sampled(
        _ number: UInt16,
        first: TimeInterval = 0,
        last: TimeInterval,
        sighted: Bool?
    ) -> ObservedConnection {
        var connection = Self.sampled(number, first: first, last: last)
        connection.sighted = sighted
        return connection
    }

    // MARK: - Present exactly when the provider looks at intervals

    @Test func `a provider that looks at intervals says whether each record is sighted, in every event`() {
        let unsaid = Self.sampled(1, last: 0, sighted: nil)
        #expect(Self.rules([.appeared(unsaid), .resynchronized]) == [.sighting(.missing)])
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), .resynchronized, .ended(Self.gone(unsaid, at: 5))]) == [
            .sighting(.missing),
        ])
        #expect(Self.rules([.appeared(open), .resynchronized, Self.fellBehind(0, 5), .appeared(unsaid)]) == [
            .sighting(.missing),
        ])
        #expect(Self.rules([.appeared(open), .resynchronized, .ended(Self.gone(open, at: 5))]).isEmpty)
    }

    @Test func `a provider with exact times has no looks, and says nothing of a sighting`() {
        for sighted in [true, false] {
            var flow = Self.flow(last: 0, received: 0)
            flow.sighted = sighted
            #expect(Self.rules([.appeared(flow), .resynchronized], Self.filter) == [.sighting(.withoutLooks)])
            let open = Self.flow(last: 0, received: 0)
            var counted = Self.flow(last: 3, received: 900)
            counted.sighted = sighted
            #expect(Self.rules([.appeared(open), .resynchronized, .updated(counted)], Self.filter) == [
                .sighting(.withoutLooks),
            ])
        }
        #expect(Self.rules([.appeared(Self.flow(last: 0, received: 0)), .resynchronized], Self.filter).isEmpty)
    }

    // MARK: - True when first reported outside a run

    @Test func `a connection first reported outside a run is sighted, and one restated in a run may not be`() {
        let notSighted = Self.sampled(1, last: 0, sighted: false)
        #expect(Self.rules([.resynchronized, .appeared(notSighted)]) == [.sighting(.appearedNotSighted)])
        // The opening and a resync restate each record as it stands.
        #expect(Self.rules([.appeared(notSighted), .resynchronized]).isEmpty)
        let open = Self.sampled(1, last: 0)
        let resync: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .appeared(notSighted), .resynchronized,
        ]
        #expect(Self.rules(resync).isEmpty)
        #expect(Self.rules([.resynchronized, .appeared(open)]).isEmpty)
    }

    // MARK: - Sent when it changes

    @Test func `a change of sighting alone is a fact that changed, and a change of the last sighting alone is not`() {
        let open = Self.sampled(1, last: 0, sighted: true)
        let lost = Self.sampled(1, last: 0, sighted: false)
        let again = Self.sampled(1, last: 10, sighted: true)
        #expect(Self.rules([.appeared(open), .resynchronized, .updated(lost), .updated(again)]).isEmpty)
        // A heartbeat is still refused, sighted or not.
        #expect(Self.rules([.appeared(open), .resynchronized, .updated(Self.sampled(1, last: 5, sighted: true))]) == [
            .heartbeat,
        ])
        #expect(Self.rules([.appeared(lost), .resynchronized, .updated(lost)]) == [.heartbeat])
        #expect(Self.rules([.appeared(open), .resynchronized, .updated(open)]) == [.heartbeat])
    }

    // MARK: - The time rule for a connection no longer sighted

    @Test func `an update that says a connection is no longer sighted carries its last sighting, maybe earlier`() {
        let first = Self.sampled(1, last: 0)
        let second = Self.sampled(2, first: 5, last: 5)
        // At the look of 10 s the second connection's holder was not read: its last real sighting was 5 s, though the
        // stream has already reported 10 s, and a gap that ended at 20 s.
        let events: [ConnectionEvent] = [
            .appeared(first), .resynchronized, .appeared(second), .appeared(Self.sampled(3, first: 10, last: 10)),
            .updated(Self.sampled(2, first: 5, last: 5, sighted: false)),
            Self.gap(10, 20), .updated(Self.sampled(1, last: 0, sighted: false)),
            // Seen again at 25 s: sighted, its moment the look's again.
            .updated(Self.sampled(2, first: 5, last: 25, sighted: true)),
            // Ended while not sighted: the end is the look's, the last sighting stays the true one.
            .ended(Self.gone(Self.sampled(1, last: 0, sighted: false), at: 30)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `a connection no longer sighted still raises the floor for what follows, though it is not checked`() {
        let open = Self.sampled(1, last: 0)
        let events: [ConnectionEvent] = [
            .appeared(open), .resynchronized, .updated(Self.sampled(1, last: 1000, sighted: false)),
            .appeared(Self.sampled(2, first: 5, last: 5)),
        ]
        #expect(Self.rules(events) == [.timeWentBack(.eventBeforeEarlierEvent)])
    }

    @Test func `while a connection is not sighted its last sighting does not move`() {
        let lost = Self.sampled(1, last: 0, sighted: false)
        let moved = Self.sampled(1, last: 5, sighted: false)
        // Moving only the last sighting is a heartbeat as well.
        #expect(Self.rules([.appeared(lost), .resynchronized, .updated(moved)]) == [
            .sighting(.lastSeenMovedWhileNotSighted), .heartbeat,
        ])
        // A resync may restate a newer one: the connection was seen again and lost in the span the subscriber lost.
        let resync: [ConnectionEvent] = [
            .appeared(lost), .resynchronized, Self.fellBehind(0, 10), .appeared(moved), .resynchronized,
        ]
        #expect(Self.rules(resync).isEmpty)
    }

    @Test func `a sighted update still reports its moment, and a sighting that goes back is still refused`() {
        let lost = Self.sampled(1, last: 0, sighted: false)
        let late = Self.sampled(2, first: 10, last: 10)
        // Seen again, it reports the look's moment: one before a moment already reported goes back.
        let seenAgain: [ConnectionEvent] = [
            .appeared(lost), .resynchronized, .appeared(late), .updated(Self.sampled(1, last: 5, sighted: true)),
        ]
        #expect(Self.rules(seenAgain) == [.timeWentBack(.eventBeforeEarlierEvent)])
        // No longer sighted, its last sighting may not go back past the one the stream reported.
        let open = Self.sampled(1, last: 5)
        #expect(Self.rules([.appeared(open), .resynchronized, .updated(Self.sampled(1, last: 2, sighted: false))]) == [
            .lastSeenWentBack,
        ])
    }
}
