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
    static func sampled(_ number: UInt8, first: TimeInterval = 0, last: TimeInterval) -> ObservedConnection {
        var connection = Sample.sampled
        connection.id = ConnectionID(rawValue: UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number)))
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

    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason = .notRunning) -> ConnectionEvent {
        .gap(ObservationGap(from: at(from), to: at(to), reason: reason)!)
    }

    static func rules(_ events: [ConnectionEvent], _ capabilities: ProviderCapabilities = .sampling) -> [Rule] {
        ConnectionStreamAudit.violations(in: events, capabilities: capabilities).map(\.rule)
    }

    // MARK: - Streams that keep the contract

    @Test func `a sampled stream with a sleep and a subscriber that fell behind breaks no rule`() {
        let first = Self.sampled(1, last: 0)
        let second = Self.sampled(2, last: 0)
        let third = Self.sampled(3, first: 40, last: 40)
        let fourth = Self.sampled(4, first: 70, last: 70)
        let secondAgain = Self.sampled(2, last: 60)
        let events: [ConnectionEvent] = [
            .appeared(first), .appeared(second),
            // Asleep from the look due at 5 s until 30 s; the first connection was gone at the look that resumed.
            Self.gap(5, 30), .ended(Self.gone(first, at: 30)),
            .appeared(third),
            // The subscriber fell behind, and the third connection ended in what it lost.
            Self.gap(41, 60, .fellBehind), .appeared(secondAgain), .appeared(fourth),
            .ended(Self.gone(secondAgain, at: 75)), .ended(Self.gone(fourth, at: 80)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `a filtered stream that updates a count and ends exactly breaks no rule`() {
        let events: [ConnectionEvent] = [
            .appeared(Self.flow(last: 0, received: 0)),
            .updated(Self.flow(last: 4, received: 16000)),
            .ended(Sample.ended(Self.flow(last: 4, received: 48000), at: Self.at(12), isExact: true)),
        ]
        #expect(Self.rules(events, Self.filter).isEmpty)
    }

    @Test func `the same stream checked event by event finds the same violations`() {
        let open = Self.sampled(1, last: 10)
        let events: [ConnectionEvent] = [
            .appeared(open), Self.gap(5, 20), .appeared(open), .ended(Self.gone(Self.sampled(1, last: 8), at: 15)),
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
            in: [.appeared(open), .appeared(open), Self.gap(0, 10), Self.gap(5, 20)],
            capabilities: .sampling
        )
        #expect(found.map(\.index) == [1, 3])
        #expect(found.map(\.rule) == [.appearedTwice, .gapsOverlap])
        #expect(found.map(\.connection) == [open.id, nil])
    }

    // MARK: - Each rule broken

    @Test func `an update or an end before the connection appeared breaks a rule`() {
        #expect(Self.rules([.ended(Self.gone(Self.sampled(1, last: 0), at: 5))]) == [.notAppeared])
        #expect(Self.rules([.updated(Self.flow(last: 4, received: 1))], Self.filter) == [.notAppeared])
    }

    @Test func `anything reported for a connection after its end breaks a rule`() {
        let open = Self.sampled(1, last: 0)
        let ended = ConnectionEvent.ended(Self.gone(open, at: 5))
        #expect(Self.rules([.appeared(open), ended, .appeared(Self.sampled(1, last: 10))]) == [.afterEnd])
        #expect(Self.rules([.appeared(open), ended, .ended(Self.gone(open, at: 10))]) == [.afterEnd])

        let flow = Self.flow(last: 0, received: 0)
        let closed = ConnectionEvent.ended(Sample.ended(flow, at: Self.at(5), isExact: true))
        #expect(Self.rules([.appeared(flow), closed, .updated(Self.flow(last: 6, received: 9))], Self.filter) == [
            .afterEnd,
        ])
    }

    @Test func `a second appearance of an open connection breaks a rule, even after a gap that lost nothing`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), .appeared(Self.sampled(1, last: 5))]) == [.appearedTwice])
        #expect(Self.rules([.appeared(open), Self.gap(1, 5), .appeared(Self.sampled(1, last: 5))]) == [
            .appearedTwice,
        ])
    }

    @Test func `an open record with an end, or a final record without one, breaks a rule`() {
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(Self.gone(open, at: 5))]) == [.endMismatch])
        #expect(Self.rules([.appeared(open), .ended(Self.sampled(1, last: 5))]) == [.endMismatch])
        let flow = Self.flow(last: 0, received: 0)
        let closedFlow = Sample.ended(Self.flow(last: 4, received: 5), at: Self.at(4), isExact: true)
        #expect(Self.rules([.appeared(flow), .updated(closedFlow)], Self.filter) == [.endMismatch])
    }

    @Test func `a record first seen after it was last seen, or last seen after its end, breaks a rule`() {
        #expect(Self.rules([.appeared(Self.sampled(1, first: 10, last: 5))]) == [.timesOutOfOrder])
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), .ended(Self.gone(Self.sampled(1, last: 20), at: 10))]) == [
            .timesOutOfOrder,
        ])
    }

    @Test func `a last sighting earlier than one already reported breaks a rule`() {
        let events: [ConnectionEvent] = [
            .appeared(Self.sampled(1, last: 10)), .ended(Self.gone(Self.sampled(1, last: 5), at: 20)),
        ]
        #expect(Self.rules(events) == [.lastSeenWentBack])
    }

    /// The facts a connection keeps from its first report.
    enum FirstSightFact: CaseIterable {
        case firstSeen
        case firstSeenIsStart
        case process
        case transport
    }

    @Test(arguments: FirstSightFact.allCases)
    func `a fact fixed at first sight that changes breaks a rule`(fact: FirstSightFact) {
        var changed = Self.flow(last: 4, received: 16000)
        switch fact {
        case .firstSeen: changed.firstSeen = Self.at(-1)
        case .firstSeenIsStart: changed.firstSeenIsStart = false
        case .process: changed.process = .known(ProcessKey(pid: 7, startMicroseconds: 1))
        case .transport: changed.transport = .tcp
        }
        #expect(Self.rules([.appeared(Self.flow(last: 0, received: 0)), .updated(changed)], Self.filter) == [
            .firstSightChanged,
        ])
    }

    @Test func `an update that changes nothing but the last sighting breaks a rule`() {
        let flow = Self.flow(last: 0, received: 0)
        #expect(Self.rules([.appeared(flow), .updated(Self.flow(last: 4, received: 0))], Self.filter) == [.heartbeat])
        #expect(Self.rules([.appeared(flow), .updated(flow)], Self.filter) == [.heartbeat])
    }

    @Test func `a record that claims more than its provider can know, or names another provider, breaks a rule`() {
        var sized = Self.sampled(1, last: 0)
        sized.bytes = .known(ByteCounts(sent: 0, received: 0))
        #expect(Self.rules([.appeared(sized)]) == [.contradictsCapabilities])

        var fromDemo = Self.sampled(1, last: 0)
        fromDemo.source = .demo
        #expect(Self.rules([.appeared(fromDemo)]) == [.contradictsCapabilities])
    }

    @Test func `a gap that starts before the previous one ended breaks a rule`() {
        #expect(Self.rules([Self.gap(0, 10), Self.gap(5, 20)]) == [.gapsOverlap])
        #expect(Self.rules([Self.gap(10, 20), Self.gap(0, 5)]) == [.gapsOverlap])
        #expect(Self.rules([Self.gap(0, 10), Self.gap(10, 20)]).isEmpty)
    }

    @Test func `a gap sent after the stream reported a later moment breaks a rule`() {
        #expect(Self.rules([.appeared(Self.sampled(1, first: 20, last: 20)), Self.gap(10, 30)]) == [.gapSentLate])
        #expect(Self.rules([.appeared(Self.sampled(1, first: 10, last: 10)), Self.gap(10, 30)]).isEmpty)
    }

    @Test func `a moment reported after a gap but before the gap ended breaks a rule`() {
        #expect(Self.rules([Self.gap(0, 30), .appeared(Self.sampled(1, first: 20, last: 20))]) == [
            .observedBeforeGapEnded,
        ])
        let open = Self.sampled(1, last: 0)
        #expect(Self.rules([.appeared(open), Self.gap(1, 30), .ended(Self.gone(open, at: 20))]) == [
            .observedBeforeGapEnded,
        ])
        #expect(Self.rules([.appeared(open), Self.gap(1, 30), .ended(Self.gone(open, at: 30))]).isEmpty)
    }

    // MARK: - After falling behind

    @Test func `after falling behind, a connection reported again reads as an update and one left out has ended`() {
        let kept = Self.sampled(1, last: 0)
        let lost = Self.sampled(2, last: 0)
        let keptAgain = Self.sampled(1, last: 10)
        let resynced: [ConnectionEvent] = [
            .appeared(kept), .appeared(lost), Self.gap(1, 10, .fellBehind), .appeared(keptAgain),
            .ended(Self.gone(keptAgain, at: 15)),
        ]
        #expect(Self.rules(resynced).isEmpty)
        #expect(Self.rules(resynced + [.ended(Self.gone(lost, at: 20))]) == [.afterEnd])
    }

    @Test func `a connection reported again once the others have moved on has ended`() {
        let kept = Self.sampled(1, last: 0)
        let new = Self.sampled(2, first: 10, last: 10)
        let events: [ConnectionEvent] = [
            .appeared(kept), Self.gap(1, 10, .fellBehind), .appeared(new), .ended(Self.gone(new, at: 12)),
            .appeared(Self.sampled(1, last: 12)),
        ]
        #expect(Self.rules(events) == [.afterEnd])
    }

    @Test func `a connection reported again after falling behind keeps its first sighting`() {
        let events: [ConnectionEvent] = [
            .appeared(Self.sampled(1, last: 0)), Self.gap(1, 10, .fellBehind),
            .appeared(Self.sampled(1, first: 10, last: 10)),
        ]
        #expect(Self.rules(events) == [.firstSightChanged])
    }
}
