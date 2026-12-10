// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The rules of the resync that follows a subscriber falling behind, each broken by a stream.
extension ProcessStreamAuditTests {
    // MARK: - The resync

    @Test func `a marker with no resync to end breaks a rule`() {
        #expect(Self.rules([.appeared(Self.running(Self.tool, last: 0)), .resynchronized]) == [.brokenResync])
        #expect(Self.rules([Self.gap(0, 5, .fellBehind), .resynchronized]) == [.brokenResync])
    }

    @Test func `a resync that reports again, or ends, what is already over breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let exitedBefore: [ProcessEvent] = [.appeared(open), .exited(Self.gone(open, at: 5)), Self.fellBehind(5, 10)]
        #expect(Self.rules(exitedBefore + [.appeared(Self.running(Self.tool, last: 5)), .resynchronized]) == [
            .afterExit,
        ])
        #expect(Self.rules(exitedBefore + [.exited(Self.gone(open, at: 6)), .resynchronized]) == [.afterExit])

        let held: [ProcessEvent] = [.appeared(open), Self.fellBehind(0, 10), .exited(Self.gone(open, at: 5))]
        #expect(Self.rules(held + [.exited(Self.gone(open, at: 6)), .resynchronized]) == [.afterExit])
        #expect(Self.rules(held + [.appeared(Self.running(Self.tool, last: 5)), .resynchronized]) == [.afterExit])
    }

    @Test func `a change inside a resync breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let events: [ProcessEvent] = [
            .appeared(open), Self.fellBehind(0, 5), .changed(Self.execed(open, last: 5)), .resynchronized,
        ]
        #expect(Self.rules(events) == [.brokenResync])
    }

    @Test func `a gap that starts no resync, inside one, breaks a rule and does not end it`() {
        let kept = Self.running(Self.root, last: 0)
        let lost = Self.running(Self.tool, last: 0)
        let events: [ProcessEvent] = [
            .appeared(kept), .appeared(lost), Self.fellBehind(0, 10), Self.gap(10, 12, .fellBehind),
            .appeared(Self.running(Self.root, last: 10)), .resynchronized, .exited(Self.gone(lost, at: 20)),
        ]
        #expect(Self.rules(events) == [.brokenResync, .afterExit])
    }

    @Test func `a resync that reports a moment after its own, or a process running and then exited, breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let late: [ProcessEvent] = [
            .appeared(open), Self.fellBehind(0, 10), .appeared(Self.running(Self.tool, last: 11)), .resynchronized,
        ]
        #expect(Self.rules(late) == [.brokenResync])
        let both: [ProcessEvent] = [
            .appeared(open), Self.fellBehind(0, 10), .appeared(Self.running(Self.tool, last: 10)),
            .exited(Self.gone(Self.running(Self.tool, last: 10), at: 10)), .resynchronized,
        ]
        #expect(Self.rules(both) == [.brokenResync])
    }

    @Test func `a resync larger than one stream may hold breaks a rule`() {
        let limit = ProviderStream.openRecordLimit
        let held = (0 ..< limit).map { Self.running(Self.key(Int32(1000 + $0)), last: 0) }
        let extra = Self.running(Self.key(Int32(1000 + limit)), first: 5, last: 5)
        let found = ProcessStreamAudit.violations(
            in: held.map { .appeared($0) } + [Self.fellBehind(0, 10)] + held.map { .appeared($0) }
                + [.appeared(extra), .resynchronized],
            capabilities: .sampling,
            personUserID: Self.person
        )
        #expect(found.map(\.rule) == [.brokenResync])
    }

    @Test func `the gap before a resync starts at the last moment the subscriber was given`() {
        let open = Self.running(Self.tool, last: 4)
        #expect(Self.rules([.appeared(open), Self.fellBehind(4, 10), .appeared(open), .resynchronized]).isEmpty)
        #expect(Self.rules([.appeared(open), Self.fellBehind(6, 10), .appeared(open), .resynchronized]) == [
            .brokenResync,
        ])
        #expect(Self.rules([.appeared(open), Self.fellBehind(2, 10), .appeared(open), .resynchronized]) == [
            .timeWentBack,
        ])
    }
}
