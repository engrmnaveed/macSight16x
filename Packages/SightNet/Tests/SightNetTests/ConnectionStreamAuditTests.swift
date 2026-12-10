// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import Testing

/// Each rule of the stream contract, kept by one stream and broken by another.
struct ConnectionStreamAuditTests {
    typealias Rule = ConnectionStreamAudit.Rule

    static let filter = ProviderCapabilities.contentFilter(watchOnly: true)

    /// A moment `seconds` after the samples' first sighting.
    static func at(_ seconds: TimeInterval) -> Date {
        Sample.seen.addingTimeInterval(seconds)
    }

    /// A connection as the sampling provider reports it while it is open, under its own identifier.
    static func sampled(_ number: UInt16, first: TimeInterval = 0, last: TimeInterval) -> ObservedConnection {
        var connection = Sample.sampled
        let (high, low) = (UInt8(number >> 8), UInt8(number & 0xFF))
        connection.id = ConnectionID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, high, low)))
        connection.firstSeen = at(first)
        connection.lastSeen = at(last)
        return connection
    }

    /// The same connection as the sampling provider ends it: found gone at a later look.
    static func gone(_ connection: ObservedConnection, at end: TimeInterval) -> ObservedConnection {
        Sample.ended(connection, at: at(end), isExact: false)
    }

    /// A connection as the content filter reports it while it is open, having received `received` bytes.
    static func flow(last: TimeInterval, received: UInt64) -> ObservedConnection {
        var connection = Sample.filtered
        connection.end = nil
        connection.firstSeen = at(0)
        connection.lastSeen = at(last)
        connection.bytes = .known(ByteCounts(sent: 100, received: received))
        return connection
    }

    /// The flow's final record, closed exactly at `end`.
    static func closed(_ connection: ObservedConnection, at end: TimeInterval) -> ObservedConnection {
        Sample.ended(connection, at: at(end), isExact: true)
    }

    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason = .notRunning) -> ConnectionEvent {
        .gap(ObservationGap(from: at(from), to: at(to), reason: reason)!)
    }

    /// The gap a subscriber that fell behind is sent, before its resync.
    static func fellBehind(_ from: TimeInterval, _ to: TimeInterval) -> ConnectionEvent {
        gap(from, to, .subscriberFellBehind)
    }

    static func rules(_ events: [ConnectionEvent], _ capabilities: ProviderCapabilities = .sampling) -> [Rule] {
        ConnectionStreamAudit.violations(in: events, capabilities: capabilities).map(\.rule)
    }

    // MARK: - Streams that keep the contract

    @Test func `a sampled stream with a sleep, a lost span and a resync breaks no rule`() {
        let first = Self.sampled(1, last: 0)
        let second = Self.sampled(2, last: 0)
        let third = Self.sampled(3, first: 40, last: 40)
        let fourth = Self.sampled(4, first: 70, last: 70)
        let secondAgain = Self.sampled(2, last: 70)
        let events: [ConnectionEvent] = [
            .appeared(first), .appeared(second), .resynchronized,
            // Asleep from the look due at 5 s until 30 s; the first connection was gone at the look that resumed.
            Self.gap(5, 30), .ended(Self.gone(first, at: 30)),
            // The provider itself lost a span: the stream simply continues.
            .appeared(third), Self.gap(40, 45, .fellBehind),
            // This subscriber fell behind: the third connection ended in what it lost and is not reported again.
            Self.fellBehind(45, 70), .appeared(secondAgain), .appeared(fourth), .resynchronized,
            .ended(Self.gone(secondAgain, at: 75)), .ended(Self.gone(fourth, at: 80)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `a filtered stream that updates a count and ends exactly breaks no rule`() {
        let events: [ConnectionEvent] = [
            .appeared(Self.flow(last: 0, received: 0)), .resynchronized,
            .updated(Self.flow(last: 4, received: 16000)),
            .ended(Self.closed(Self.flow(last: 4, received: 48000), at: 12)),
        ]
        #expect(Self.rules(events, Self.filter).isEmpty)
    }

    @Test func `after a span the provider itself lost, records open before it stay open`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([
            .appeared(open), .resynchronized, Self.gap(5, 10, .fellBehind), .ended(Self.gone(open, at: 10)),
        ]).isEmpty)

        let flow = Self.flow(last: 0, received: 0)
        let events: [ConnectionEvent] = [
            .appeared(flow), .resynchronized, Self.gap(1, 3, .fellBehind), .updated(Self.flow(last: 3, received: 900)),
        ]
        #expect(Self.rules(events, Self.filter).isEmpty)
    }

    @Test func `a resync may end, with its final record, what it still holds that closed in the lost span`() {
        let kept = Self.flow(last: 0, received: 0)
        var other = Self.flow(last: 0, received: 0)
        other.id = Sample.unattributed.id
        let keptAgain = Self.flow(last: 15, received: 4000)
        let otherFinal = Self.closed(Self.flow(last: 8, received: 7000), at: 9)
        var closedOther = otherFinal
        closedOther.id = other.id
        var endedAgain = Self.closed(Self.flow(last: 8, received: 7000), at: 25)
        endedAgain.id = other.id
        let opening: [ConnectionEvent] = [.appeared(kept), .appeared(other), .resynchronized, Self.fellBehind(0, 20)]
        let either = [
            [.appeared(keptAgain), .ended(closedOther), .resynchronized],
            [.ended(closedOther), .appeared(keptAgain), .resynchronized],
        ] as [[ConnectionEvent]]
        for run in either {
            #expect(Self.rules(opening + run, Self.filter).isEmpty)
            #expect(Self.rules(opening + run + [.ended(endedAgain)], Self.filter) == [.afterEnd])
        }
    }

    @Test func `a record reported again in a resync restates what is known, even from before the gap ended`() {
        let flow = Self.flow(last: 0, received: 0)
        let events: [ConnectionEvent] = [
            .appeared(flow), .resynchronized, Self.fellBehind(0, 20), .appeared(flow), .resynchronized,
        ]
        #expect(Self.rules(events, Self.filter).isEmpty)
    }

    @Test func `a second fall behind voids the resync, and only the run that reaches its marker counts`() {
        let first = Self.sampled(1, last: 0)
        let second = Self.sampled(2, last: 0)
        let events: [ConnectionEvent] = [
            .appeared(first), .appeared(second), .resynchronized,
            Self.fellBehind(0, 10), .appeared(Self.sampled(1, last: 10)),
            Self.fellBehind(10, 20), .appeared(Self.sampled(1, last: 20)), .appeared(Self.sampled(2, last: 20)),
            .resynchronized, .ended(Self.gone(Self.sampled(2, last: 20), at: 25)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `what a resync neither reports again nor ends ended inside its gap`() {
        let kept = Self.sampled(1, last: 0)
        let lost = Self.sampled(2, last: 0)
        let keptAgain = Self.sampled(1, last: 10)
        let resynced: [ConnectionEvent] = [
            .appeared(kept), .appeared(lost), .resynchronized, Self.fellBehind(0, 10), .appeared(keptAgain),
            .resynchronized,
        ]
        #expect(Self.rules(resynced).isEmpty)
        #expect(Self.rules(resynced + [.ended(Self.gone(lost, at: 20))]) == [.afterEnd])
        #expect(Self.rules(resynced + [.appeared(Self.sampled(2, last: 20))]) == [.afterEnd])
    }

    @Test func `the same stream checked event by event finds the same violations`() {
        let open = Self.sampled(1, last: 10)
        let events: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.gap(5, 20), .appeared(open),
            .ended(Self.gone(Self.sampled(1, last: 8), at: 15)),
        ]
        var audit = ConnectionStreamAudit(capabilities: .sampling)
        for event in events {
            audit.check(event)
        }
        let whole = ConnectionStreamAudit.violations(in: events, capabilities: .sampling)
        #expect(audit.violations == whole)
        #expect(whole.count >= 4)
    }

    @Test func `a violation says where it is, which rule it breaks and which connection it reports`() {
        let open = Self.sampled(1, last: 0)
        let found = ConnectionStreamAudit.violations(
            in: [.appeared(open), .appeared(open), .resynchronized, Self.gap(0, 10), Self.gap(5, 20)],
            capabilities: .sampling
        )
        #expect(found.map(\.index) == [1, 4])
        #expect(found.map(\.rule) == [.appearedTwice, .timeWentBack(.gapBeforeEarlierMoment)])
        #expect(found.map(\.connection) == [open.id, nil])
    }

    // MARK: - One life per identifier

    @Test func `an update or an end before the connection appeared breaks a rule`() {
        #expect(Self.rules([.resynchronized, .ended(Self.gone(Self.sampled(1, last: 0), at: 5))]) == [.notAppeared])
        #expect(Self.rules([.resynchronized, .updated(Self.flow(last: 4, received: 1))], Self.filter) == [
            .notAppeared,
        ])
        // A resync ends only what the subscriber held.
        let stranger = Self.gone(Self.sampled(9, last: 0), at: 5)
        #expect(Self.rules([Self.fellBehind(0, 10), .ended(stranger), .resynchronized]) == [.notAppeared])
    }

    @Test func `anything reported for a connection after its end breaks a rule, and does not reopen it`() {
        let open = Self.sampled(1, last: 0)
        let ended = ConnectionEvent.ended(Self.gone(open, at: 5))
        #expect(Self.rules([.appeared(open), .resynchronized, ended, .appeared(Self.sampled(1, last: 10))]) == [
            .afterEnd,
        ])
        #expect(Self.rules([.appeared(open), .resynchronized, ended, .ended(Self.gone(open, at: 10))]) == [.afterEnd])

        let flow = Self.flow(last: 0, received: 0)
        let closed = ConnectionEvent.ended(Self.closed(flow, at: 5))
        let again: [ConnectionEvent] = [
            .appeared(flow), .resynchronized, closed, .appeared(Self.flow(last: 6, received: 0)), .updated(Self.flow(
                last: 7,
                received: 9
            )),
        ]
        #expect(Self.rules(again, Self.filter) == [.afterEnd, .afterEnd])
    }

    @Test func `a second appearance of an open connection breaks a rule, after a gap that starts no resync too`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), .resynchronized, .appeared(Self.sampled(1, last: 5))]) == [.appearedTwice])
        for reason in GapReason.allCases where !reason.startsResync {
            let events: [ConnectionEvent] = [
                .appeared(open), .resynchronized,
                Self.gap(1, 5, reason),
                .appeared(Self.sampled(1, last: 5)),
            ]
            #expect(Self.rules(events) == [.appearedTwice])
        }
        let twiceInRun: [ConnectionEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 5), .appeared(open), .appeared(open), .resynchronized,
        ]
        #expect(Self.rules(twiceInRun) == [.appearedTwice])
    }

    @Test func `more open connections than one stream may report breaks a rule`() {
        let limit = ProviderStream.openRecordLimit
        let atLimit = (0 ..< limit).map { ConnectionEvent.appeared(Self.sampled(UInt16($0), last: 0)) }
        #expect(Self.rules(atLimit + [.resynchronized]).isEmpty)
        let found = ConnectionStreamAudit.violations(
            in: atLimit + [.resynchronized, .appeared(Self.sampled(UInt16(limit), first: 5, last: 5))],
            capabilities: .sampling
        )
        #expect(found.map(\.rule) == [.tooManyOpen])
        #expect(found.map(\.index) == [limit + 1])
        // An opening too long for one buffer breaks the run's own limit.
        #expect(Self.rules(atLimit + [.appeared(Self.sampled(UInt16(limit), last: 0)), .resynchronized]) == [
            .brokenResync(.tooLarge),
        ])
    }
}
