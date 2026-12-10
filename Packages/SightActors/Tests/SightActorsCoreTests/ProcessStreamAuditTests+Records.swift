// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The rules each record keeps, and the rule that a stream's times never go back, each broken by a stream.
extension ProcessStreamAuditTests {
    // MARK: - Each record

    @Test func `a running record with an exit, or a final record without one, breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(Self.gone(open, at: 5))]) == [.exitMismatch])
        #expect(Self.rules([.appeared(open), .resynchronized, .exited(Self.running(Self.tool, last: 5))]) == [
            .exitMismatch,
        ])
        #expect(Self
            .rules([.appeared(open), .resynchronized, .changed(Self.gone(Self.execed(open, last: 4), at: 4))]) == [
                .exitMismatch,
            ])
    }

    @Test func `a record first seen after it was last seen, or last seen after its exit, breaks a rule`() {
        #expect(Self.rules([.appeared(Self.running(Self.tool, first: 10, last: 5))]) == [.timesOutOfOrder])
        let events: [ProcessEvent] = [
            .appeared(Self.running(Self.tool, last: 0)), .resynchronized,
            .exited(Self.gone(Self.running(Self.tool, last: 20), at: 10)),
        ]
        #expect(Self.rules(events) == [.timesOutOfOrder])
    }

    @Test func `a last sighting earlier than one already reported breaks a rule, in a resync too`() {
        let events: [ProcessEvent] = [
            .appeared(Self.running(Self.tool, last: 10)), .resynchronized,
            .exited(Self.gone(Self.running(Self.tool, last: 5), at: 20)),
        ]
        #expect(Self.rules(events) == [.lastSeenWentBack])
        let resync: [ProcessEvent] = [
            .appeared(Self.running(Self.tool, last: 10)), .resynchronized, Self.fellBehind(10, 20),
            .appeared(Self.running(Self.tool, last: 5)), .resynchronized,
        ]
        #expect(Self.rules(resync) == [.lastSeenWentBack])
    }

    @Test func `a first sighting or a parent that changes breaks a rule, in a resync too`() {
        let open = Self.running(Self.tool, parent: Self.shell, last: 0)
        var later = Self.execed(open, last: 5)
        later.firstSeen = Self.at(-1)
        #expect(Self.rules([.appeared(open), .resynchronized, .changed(later)]) == [.firstSightChanged])

        var adopted = Self.execed(open, last: 5)
        adopted.parent = .known(ProcessKey(pid: 1, startMicroseconds: 1))
        #expect(Self.rules([.appeared(open), .resynchronized, .changed(adopted)]) == [.firstSightChanged])
        #expect(Self.rules([
            .appeared(open),
            .resynchronized,
            Self.fellBehind(0, 5),
            .appeared(adopted),
            .resynchronized,
        ]) == [
            .firstSightChanged,
        ])
    }

    @Test func `a change that changes nothing but the last sighting breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self
            .rules([.appeared(open), .resynchronized, .changed(Self.running(Self.tool, last: 5))]) == [.heartbeat])
        #expect(Self.rules([.appeared(open), .resynchronized, .changed(open)]) == [.heartbeat])
    }

    @Test func `a record that claims more than its provider can know, or names another provider, breaks a rule`() {
        var others = Self.running(Self.tool, last: 0)
        others.ownerUserID = .known(0)
        #expect(Self.rules([.appeared(others)]) == [.contradictsCapabilities])

        // With no owner, a record is held to the table for other accounts.
        var noOwner = Self.running(Self.tool, last: 0)
        noOwner.ownerUserID = .unknown(.notReported)
        #expect(Self.rules([.appeared(noOwner)]) == [.contradictsCapabilities])
        noOwner.workingDirectory = .unknown(.notCovered)
        #expect(Self.rules([.appeared(noOwner)]).isEmpty)

        var fromDemo = Self.running(Self.tool, last: 0)
        fromDemo.source = .demo
        #expect(Self.rules([.appeared(fromDemo)]) == [.contradictsCapabilities])
    }

    // MARK: - Times

    @Test func `a moment earlier than any the stream reported before breaks a rule`() {
        let events: [ProcessEvent] = [
            .resynchronized, .appeared(Self.running(Self.root, first: 10, last: 10)), .appeared(Self.running(
                Self.shell,
                first: 5,
                last: 5
            )),
            .appeared(Self.running(Self.tool, first: 7, last: 7)),
        ]
        #expect(Self.rules(events) == [
            .timeWentBack(.eventBeforeEarlierEvent),
            .timeWentBack(.eventBeforeEarlierEvent),
        ])
        // Back by less than a second is still back.
        let halfSecond: [ProcessEvent] = [
            .resynchronized, .appeared(Self.running(Self.root, first: 10, last: 10)),
            .appeared(Self.running(Self.shell, first: 9.5, last: 9.5)),
        ]
        #expect(Self.rules(halfSecond) == [.timeWentBack(.eventBeforeEarlierEvent)])
    }

    @Test func `a wall clock set back an hour breaks the time rule, and a clock that cannot go back keeps it`() {
        let open = Self.running(Self.tool, first: 3600, last: 3600)
        #expect(Self.rules([.appeared(open), .resynchronized, .changed(Self.execed(open, last: 5))]) == [
            .timesOutOfOrder, .timeWentBack(.eventBeforeEarlierEvent), .lastSeenWentBack,
        ])
        #expect(Self.rules([.appeared(open), .resynchronized, .changed(Self.execed(open, last: 3605))]).isEmpty)
    }

    @Test func `a gap reports its start and then its end, and neither goes back`() {
        let gapBack = [ProcessStreamAudit.Rule.timeWentBack(.gapBeforeEarlierMoment)]
        let insideGap = [ProcessStreamAudit.Rule.timeWentBack(.eventBeforeGapEnd)]
        let marker = ProcessEvent.resynchronized
        #expect(Self.rules([marker, Self.gap(0, 10), Self.gap(5, 20)]) == gapBack)
        #expect(Self.rules([marker, Self.gap(10, 20), Self.gap(0, 5)]) == gapBack)
        #expect(Self
            .rules([.appeared(Self.running(Self.tool, first: 20, last: 20)), marker, Self.gap(10, 30)]) == gapBack)
        #expect(Self
            .rules([marker, Self.gap(0, 30), .appeared(Self.running(Self.tool, first: 20, last: 20))]) == insideGap)
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(open), marker, Self.gap(1, 30), .exited(Self.gone(open, at: 20))]) == insideGap)
    }
}
