// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The rules of the resync that follows a subscriber falling behind, each broken by a stream.
extension ProcessStreamAuditTests {
    // MARK: - The resync

    @Test func `a marker with no resync to end breaks a rule`() {
        let broken = [ProcessStreamAudit.Rule.brokenResync(.markerWithoutResync)]
        #expect(Self.rules([.appeared(Self.running(Self.tool, last: 0)), .resynchronized, .resynchronized]) == broken)
        #expect(Self.rules([.resynchronized, Self.gap(0, 5, .fellBehind), .resynchronized]) == broken)
    }

    @Test func `a resync that reports again, or ends, what is already over breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let exitedBefore: [ProcessEvent] = [
            .appeared(open), .resynchronized, .exited(Self.gone(open, at: 5)), Self.fellBehind(5, 10),
        ]
        #expect(Self.rules(exitedBefore + [.appeared(Self.running(Self.tool, last: 5)), .resynchronized]) == [
            .afterExit,
        ])
        #expect(Self.rules(exitedBefore + [.exited(Self.gone(open, at: 6)), .resynchronized]) == [.afterExit])

        let held: [ProcessEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .exited(Self.gone(open, at: 5)),
        ]
        #expect(Self.rules(held + [.exited(Self.gone(open, at: 6)), .resynchronized]) == [.afterExit])
        #expect(Self.rules(held + [.appeared(Self.running(Self.tool, last: 5)), .resynchronized]) == [.afterExit])
    }

    @Test func `a change inside a resync breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let events: [ProcessEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 5), .changed(Self.execed(open, last: 5)),
            .resynchronized,
        ]
        #expect(Self.rules(events) == [.brokenResync(.changeInResync)])
    }

    @Test func `a gap that starts no resync, inside one, breaks a rule and does not end it`() {
        let kept = Self.running(Self.root, last: 0)
        let lost = Self.running(Self.tool, last: 0)
        let events: [ProcessEvent] = [
            .appeared(kept), .appeared(lost), .resynchronized, Self.fellBehind(0, 10), Self.gap(10, 12, .fellBehind),
            .appeared(Self.running(Self.root, last: 10)), .resynchronized, .exited(Self.gone(lost, at: 20)),
        ]
        #expect(Self.rules(events) == [.brokenResync(.otherGapInResync), .afterExit])
    }

    @Test func `a resync that reports a moment after its own, or a process running and then exited, breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let late: [ProcessEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .appeared(Self.running(Self.tool, last: 11)),
            .resynchronized,
        ]
        #expect(Self.rules(late) == [.brokenResync(.momentAfterResync)])
        let both: [ProcessEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .appeared(Self.running(Self.tool, last: 10)),
            .exited(Self.gone(Self.running(Self.tool, last: 10), at: 10)), .resynchronized,
        ]
        #expect(Self.rules(both) == [.brokenResync(.openAndEnded)])
    }

    @Test func `a resync larger than one stream may hold breaks a rule`() {
        let limit = ProviderStream.openRecordLimit
        let held = (0 ..< limit).map { Self.running(Self.key(Int32(1000 + $0)), last: 0) }
        let extra = Self.running(Self.key(Int32(1000 + limit)), first: 5, last: 5)
        let found = ProcessStreamAudit.violations(
            in: held.map { .appeared($0) } + [.resynchronized, Self.fellBehind(0, 10)] + held.map { .appeared($0) }
                + [.appeared(extra), .resynchronized],
            capabilities: .sampling,
            personUserID: Self.person
        )
        #expect(found.map(\.rule) == [.brokenResync(.tooLarge)])
    }

    @Test func `the gap before a resync starts at the last moment the subscriber was given`() {
        let open = Self.running(Self.tool, last: 4)
        let opening: [ProcessEvent] = [.appeared(open), .resynchronized]
        #expect(Self.rules(opening + [Self.fellBehind(4, 10), .appeared(open), .resynchronized]).isEmpty)
        #expect(Self.rules(opening + [Self.fellBehind(6, 10), .appeared(open), .resynchronized]) == [
            .brokenResync(.gapNotAtLastMoment),
        ])
        #expect(Self.rules(opening + [Self.fellBehind(2, 10), .appeared(open), .resynchronized]) == [
            .timeWentBack(.gapBeforeEarlierMoment),
        ])
    }

    @Test func `a process first reported in a resync holds its pid once the resync is over`() {
        let open = Self.running(Self.root, last: 0)
        let new = Self.running(Self.tool, first: 8, last: 10)
        let resynced: [ProcessEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 10), .appeared(Self.running(Self.root, last: 10)),
            .appeared(new), .resynchronized,
        ]
        let reused = Self.running(Self.key(300, started: 12_000_000), first: 12, last: 12)
        #expect(Self.rules(resynced + [.appeared(reused)]) == [.pidInUse])
        #expect(Self.rules(resynced + [.exited(Self.gone(new, at: 12)), .appeared(reused)]).isEmpty)
    }
}
