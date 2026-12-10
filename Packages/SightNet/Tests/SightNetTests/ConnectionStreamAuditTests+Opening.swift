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

    // MARK: - A run that never ended (the second check's Q4)

    @Test func `a stream that never sends the opening's marker is inside a run, and finishing it is a breach`() {
        // The second check's hole: without the marker, even records going back in time passed.
        var audit = ConnectionStreamAudit(capabilities: .sampling)
        #expect(audit.isInsideRun)
        for last in [5.0, 1, 0] {
            audit.check(.appeared(Self.sampled(UInt16(last) + 1, last: last)))
        }
        #expect(audit.violations.isEmpty)
        #expect(audit.isInsideRun)
        let breach = audit.finish()
        #expect(breach?.rule == .brokenResync(.runNotEnded))
        #expect(breach?.index == 3)
        #expect(audit.violations.map(\.rule) == [.brokenResync(.runNotEnded)])
    }

    @Test func `once the marker came, finishing is no breach; a resync left open is one`() {
        let open = Self.sampled(1, last: 0)
        var audit = ConnectionStreamAudit(capabilities: .sampling)
        for event: ConnectionEvent in [.appeared(open), .resynchronized] {
            audit.check(event)
        }
        #expect(!audit.isInsideRun)
        #expect(audit.finish() == nil)
        for event: ConnectionEvent in [Self.fellBehind(0, 10), .appeared(Self.sampled(1, last: 10))] {
            audit.check(event)
        }
        #expect(audit.isInsideRun)
        #expect(audit.finish()?.rule == .brokenResync(.runNotEnded))
        audit.check(.resynchronized)
        #expect(!audit.isInsideRun)
        #expect(audit.violations.map(\.rule) == [.brokenResync(.runNotEnded)])
    }

    @Test func `a recorded stream is held to ending its runs only when asked`() {
        let events: [ConnectionEvent] = [.appeared(Self.sampled(1, last: 0))]
        #expect(ConnectionStreamAudit.violations(in: events, capabilities: .sampling).isEmpty)
        #expect(ConnectionStreamAudit.violations(in: events, capabilities: .sampling, finished: true).map(\.rule) == [
            .brokenResync(.runNotEnded),
        ])
        #expect(ConnectionStreamAudit.violations(
            in: events + [.resynchronized],
            capabilities: .sampling,
            finished: true
        )
        .isEmpty)
    }
}
