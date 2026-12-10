// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// The rules each record keeps, and the rule that a stream's times never go back, each broken by a stream.
extension ConnectionStreamAuditTests {
    // MARK: - Each record

    @Test func `an open record with an end, or a final record without one, breaks a rule`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(Self.gone(open, at: 5))]) == [.endMismatch])
        #expect(Self.rules([.appeared(open), .resynchronized, .ended(Self.sampled(1, last: 5))]) == [.endMismatch])
        let flow = Self.flow(last: 0, received: 0)
        #expect(Self.rules(
            [.appeared(flow), .resynchronized, .updated(Self.closed(Self.flow(last: 4, received: 5), at: 4))],
            Self.filter
        ) == [
            .endMismatch,
        ])
    }

    @Test func `a record first seen after it was last seen, or last seen after its end, breaks a rule`() {
        #expect(Self.rules([.appeared(Self.sampled(1, first: 10, last: 5))]) == [.timesOutOfOrder])
        let open = Self.sampled(1, last: 0)
        #expect(Self
            .rules([.appeared(open), .resynchronized, .ended(Self.gone(Self.sampled(1, last: 20), at: 10))]) == [
                .timesOutOfOrder,
            ])
    }

    @Test func `a last sighting earlier than one already reported breaks a rule, in a resync too`() {
        let events: [ConnectionEvent] = [
            .appeared(Self.sampled(1, last: 10)), .resynchronized, .ended(Self.gone(Self.sampled(1, last: 5), at: 20)),
        ]
        #expect(Self.rules(events) == [.lastSeenWentBack])
        let resync: [ConnectionEvent] = [
            .appeared(Self.sampled(1, last: 10)), .resynchronized, Self.fellBehind(10, 20),
            .appeared(Self.sampled(1, last: 5)),
            .resynchronized,
        ]
        #expect(Self.rules(resync) == [.lastSeenWentBack])
    }

    /// The facts a connection keeps from its first report.
    enum FirstSightFact: CaseIterable {
        case firstSeen
        case firstSeenIsStart
        case process
        case transport
        case direction
    }

    @Test(arguments: FirstSightFact.allCases)
    func `a fact fixed at first sight that changes breaks a rule`(fact: FirstSightFact) {
        var changed = Self.flow(last: 4, received: 16000)
        switch fact {
        case .firstSeen: changed.firstSeen = Self.at(-1)
        case .firstSeenIsStart: changed.firstSeenIsStart = false
        case .process: changed.process = .known(ProcessKey(pid: 7, startMicroseconds: 1))
        case .transport: changed.transport = .tcp
        case .direction: changed.direction = .known(.inbound)
        }
        #expect(Self.rules(
            [.appeared(Self.flow(last: 0, received: 0)), .resynchronized, .updated(changed)],
            Self.filter
        ) == [
            .firstSightChanged,
        ])
        let resync: [ConnectionEvent] = [
            .appeared(Self.flow(last: 0, received: 0)), .resynchronized, Self.fellBehind(0, 4), .appeared(changed),
            .resynchronized,
        ]
        #expect(Self.rules(resync, Self.filter) == [.firstSightChanged])
    }

    @Test func `an update that changes nothing but the last sighting breaks a rule`() {
        let flow = Self.flow(last: 0, received: 0)
        #expect(Self
            .rules([.appeared(flow), .resynchronized, .updated(Self.flow(last: 4, received: 0))], Self.filter) == [
                .heartbeat,
            ])
        #expect(Self.rules([.appeared(flow), .resynchronized, .updated(flow)], Self.filter) == [.heartbeat])
    }

    @Test func `a record that claims more than its provider can know, or names another provider, breaks a rule`() {
        var sized = Self.sampled(1, last: 0)
        sized.bytes = .known(ByteCounts(sent: 0, received: 0))
        #expect(Self.rules([.appeared(sized)]) == [.contradictsCapabilities])

        var fromDemo = Self.sampled(1, last: 0)
        fromDemo.source = .demo
        #expect(Self.rules([.appeared(fromDemo)]) == [.contradictsCapabilities])
    }

    // MARK: - Times

    @Test func `a moment earlier than any the stream reported before breaks a rule`() {
        let events: [ConnectionEvent] = [
            .resynchronized, .appeared(Self.sampled(1, first: 10, last: 10)), .appeared(Self.sampled(
                2,
                first: 5,
                last: 5
            )),
            .appeared(Self.sampled(3, first: 7, last: 7)),
        ]
        #expect(Self.rules(events) == [
            .timeWentBack(.eventBeforeEarlierEvent),
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
        // Back by less than a second is still back.
        let halfSecond: [ConnectionEvent] = [
            .resynchronized, .appeared(Self.sampled(1, first: 10, last: 10)), .appeared(Self.sampled(
                2,
                first: 9.5,
                last: 9.5
            )),
        ]
        #expect(Self.rules(halfSecond) == [.timeWentBack(.eventBeforeEarlierEvent)])
    }

    @Test func `a wall clock set back an hour breaks the time rule, and a clock that cannot go back keeps it`() {
        let wallClock: [ConnectionEvent] = [
            .resynchronized, .appeared(Self.sampled(1, first: 3600, last: 3600)), .appeared(Self.sampled(
                2,
                first: 5,
                last: 5
            )),
            .ended(Self.gone(Self.sampled(1, first: 3600, last: 3600), at: 5)),
        ]
        #expect(Self.rules(wallClock) == [
            .timeWentBack(.eventBeforeEarlierEvent), .timesOutOfOrder, .timeWentBack(.eventBeforeEarlierEvent),
        ])
        let monotonic: [ConnectionEvent] = [
            .resynchronized, .appeared(Self.sampled(1, first: 3600, last: 3600)), .appeared(Self.sampled(
                2,
                first: 3605,
                last: 3605
            )),
            .ended(Self.gone(Self.sampled(1, first: 3600, last: 3600), at: 3605)),
        ]
        #expect(Self.rules(monotonic).isEmpty)
    }

    @Test func `a gap reports its start and then its end, and neither goes back`() {
        let gapBack = [ConnectionStreamAudit.Rule.timeWentBack(.gapBeforeEarlierMoment)]
        let insideGap = [ConnectionStreamAudit.Rule.timeWentBack(.eventBeforeGapEnd)]
        let marker = ConnectionEvent.resynchronized
        #expect(Self.rules([marker, Self.gap(0, 10), Self.gap(5, 20)]) == gapBack)
        #expect(Self.rules([marker, Self.gap(10, 20), Self.gap(0, 5)]) == gapBack)
        #expect(Self.rules([marker, Self.gap(0, 10), Self.gap(10, 20)]).isEmpty)
        #expect(Self.rules([.appeared(Self.sampled(1, first: 20, last: 20)), marker, Self.gap(10, 30)]) == gapBack)
        #expect(Self.rules([.appeared(Self.sampled(1, first: 10, last: 10)), marker, Self.gap(10, 30)]).isEmpty)
        #expect(Self.rules([marker, Self.gap(0, 30), .appeared(Self.sampled(1, first: 20, last: 20))]) == insideGap)
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), marker, Self.gap(1, 30), .ended(Self.gone(open, at: 20))]) == insideGap)
        #expect(Self.rules([.appeared(open), marker, Self.gap(1, 30), .ended(Self.gone(open, at: 30))]).isEmpty)
    }

    @Test func `an exact close inside an earlier gap, delivered after it, is flagged until M2-01 rules on it`() {
        let flow = Self.flow(last: 0, received: 0)
        let events: [ConnectionEvent] = [
            .appeared(flow), .resynchronized, Self.gap(1, 5, .sourceFailed),
            .ended(Self.closed(Self.flow(last: 0, received: 9), at: 3)),
        ]
        #expect(Self.rules(events, Self.filter) == [.timeWentBack(.eventBeforeGapEnd)])
    }

    @Test func `a connection that waited over the limit is admitted later, stamped with the moment it is admitted`() {
        let limit = ProviderStream.openRecordLimit
        let held = (0 ..< limit).map { ConnectionEvent.appeared(Self.sampled(UInt16($0), first: 0, last: 10)) }
            + [.resynchronized]
        let ended = ConnectionEvent.ended(Self.gone(Self.sampled(0, first: 0, last: 10), at: 20))
        // First sighted at 5, while the stream was full; admitted at the look of 20, when a place came free.
        let admitted = Self.sampled(UInt16(limit), first: 5, last: 20)
        #expect(Self.rules(held + [ended, .appeared(admitted)]).isEmpty)
        var stale = admitted
        stale.lastSeen = Self.at(5)
        #expect(Self.rules(held + [ended, .appeared(stale)]) == [.timeWentBack(.eventBeforeEarlierEvent)])
        #expect(Self.rules(held + [.appeared(admitted)]) == [.tooManyOpen])
    }
}
