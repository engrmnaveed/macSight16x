// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// The rules of the resync that follows a subscriber falling behind, each broken by a stream.
extension ConnectionStreamAuditTests {
    // MARK: - The resync

    @Test func `a marker with no resync to end breaks a rule`() {
        let broken = [ConnectionStreamAudit.Rule.brokenResync(.markerWithoutResync)]
        #expect(Self.rules([.appeared(Self.sampled(1, last: 0)), .resynchronized, .resynchronized]) == broken)
        #expect(Self.rules([.resynchronized, Self.gap(0, 5, .fellBehind), .resynchronized]) == broken)
    }

    @Test func `a resync that reports again, or ends, what is already over breaks a rule`() {
        let open = Self.sampled(1, last: 0)
        let endedBefore: [ConnectionEvent] = [
            .appeared(open), .resynchronized, .ended(Self.gone(open, at: 5)), Self.fellBehind(5, 10),
        ]
        #expect(Self.rules(endedBefore + [.appeared(Self.sampled(1, last: 5)), .resynchronized]) == [.afterEnd])
        #expect(Self.rules(endedBefore + [.ended(Self.gone(open, at: 6)), .resynchronized]) == [.afterEnd])

        let held: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .ended(Self.gone(open, at: 5)),
        ]
        #expect(Self.rules(held + [.ended(Self.gone(open, at: 6)), .resynchronized]) == [.afterEnd])
        #expect(Self.rules(held + [.appeared(Self.sampled(1, last: 5)), .resynchronized]) == [.afterEnd])
    }

    @Test func `an update inside a resync breaks a rule`() {
        let flow = Self.flow(last: 0, received: 0)
        let events: [ConnectionEvent] = [
            .appeared(flow), .resynchronized, Self.fellBehind(0, 5), .updated(Self.flow(last: 5, received: 9)),
            .resynchronized,
        ]
        #expect(Self.rules(events, Self.filter) == [.brokenResync(.changeInResync)])
    }

    @Test func `a gap that starts no resync, inside one, breaks a rule and does not end it`() {
        let kept = Self.sampled(1, last: 0)
        let lost = Self.sampled(2, last: 0)
        let events: [ConnectionEvent] = [
            .appeared(kept), .appeared(lost), .resynchronized, Self.fellBehind(0, 10), Self.gap(10, 12, .fellBehind),
            .appeared(Self.sampled(1, last: 10)), .resynchronized, .ended(Self.gone(lost, at: 20)),
        ]
        #expect(Self.rules(events) == [.brokenResync(.otherGapInResync), .afterEnd])
    }

    @Test func `a resync that reports a moment after its own breaks a rule`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([
            .appeared(open),
            .resynchronized,
            Self.fellBehind(0, 10),
            .appeared(Self.sampled(1, last: 11)),
            .resynchronized,
        ]) == [
            .brokenResync(.momentAfterResync),
        ])
        #expect(Self
            .rules([
                .appeared(open), .resynchronized, Self.fellBehind(0, 10), .ended(Self.gone(open, at: 11)),
                .resynchronized,
            ]) == [
                .brokenResync(.momentAfterResync),
            ])
    }

    @Test func `a resync that reports a connection open and then ends it breaks a rule`() {
        let open = Self.sampled(1, last: 0)
        let events: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .appeared(Self.sampled(1, last: 10)),
            .ended(Self.gone(Self.sampled(1, last: 10), at: 10)), .resynchronized,
        ]
        #expect(Self.rules(events) == [.brokenResync(.openAndEnded)])
    }

    @Test func `a resync larger than one stream may hold breaks a rule`() {
        let limit = ProviderStream.openRecordLimit
        let held = (0 ..< limit).map { Self.sampled(UInt16($0), last: 0) }
        let run = held.map { ConnectionEvent.appeared($0) }
        let found = ConnectionStreamAudit.violations(
            in: held.map { .appeared($0) } + [.resynchronized, Self.fellBehind(0, 10)] + run
                + [.appeared(Self.sampled(UInt16(limit), first: 5, last: 5)), .resynchronized],
            capabilities: .sampling
        )
        #expect(found.map(\.rule) == [.brokenResync(.tooLarge)])
    }

    @Test func `the gap before a resync starts at the last moment the subscriber was given`() {
        let open = Self.sampled(1, last: 4)
        let opening: [ConnectionEvent] = [.appeared(open), .resynchronized]
        #expect(Self.rules(opening + [Self.fellBehind(4, 10), .appeared(open), .resynchronized]).isEmpty)
        #expect(Self.rules(opening + [Self.fellBehind(6, 10), .appeared(open), .resynchronized]) == [
            .brokenResync(.gapNotAtLastMoment),
        ])
        #expect(Self.rules(opening + [Self.fellBehind(2, 10), .appeared(open), .resynchronized]) == [
            .timeWentBack(.gapBeforeEarlierMoment),
        ])
    }
}
