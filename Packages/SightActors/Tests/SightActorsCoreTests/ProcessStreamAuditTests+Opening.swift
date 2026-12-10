// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// The opening is a resync from nothing: records as they stand, ancestors first whatever their moments, ended by the
/// marker, and nothing after it earlier than the latest moment it carried.
extension ProcessStreamAuditTests {
    @Test func `an opening lists a process after its ancestors whatever their moments, and ends with the marker`() {
        let root = Self.running(Self.root, last: 5)
        // Not read at the latest look: it keeps its older sighting.
        let aged = Self.running(Self.shell, parent: Self.root, last: 0)
        let events: [ProcessEvent] = [
            .appeared(root), .appeared(aged), .resynchronized, .changed(Self.execed(root, last: 10)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `a process listed in the opening before an ancestor breaks the order, at another moment too`() {
        let root = Self.running(Self.root, last: 5)
        let aged = Self.running(Self.shell, parent: Self.root, last: 0)
        #expect(Self.rules([.appeared(aged), .appeared(root), .resynchronized]) == [.descendantFirst])
        let tool = Self.running(Self.tool, parent: Self.shell, last: 9)
        #expect(Self.rules([.appeared(root), .appeared(tool), .appeared(aged), .resynchronized]) == [.descendantFirst])
    }

    @Test func `after the marker, nothing reports a moment before the latest the opening carried`() {
        let root = Self.running(Self.root, last: 5)
        let aged = Self.running(Self.shell, parent: Self.root, last: 0)
        let events: [ProcessEvent] = [
            .appeared(root),
            .appeared(aged),
            .resynchronized,
            .exited(Self.gone(aged, at: 3)),
        ]
        #expect(Self.rules(events) == [.timeWentBack(.eventBeforeEarlierEvent)])
        #expect(Self.rules([.appeared(root), .appeared(aged), .resynchronized, .exited(Self.gone(aged, at: 5))])
            .isEmpty)
    }

    @Test func `an opening that never ends with the marker is flagged at its first change`() {
        let root = Self.running(Self.root, last: 0)
        #expect(Self.rules([.appeared(root), .changed(Self.execed(root, last: 5))]) == [
            .brokenResync(.changeInResync),
        ])
        #expect(Self.rules([.appeared(root), Self.gap(0, 5)]) == [.brokenResync(.otherGapInResync)])
    }

    @Test func `an empty opening is the marker alone, and a second marker has no run to end`() {
        let root = Self.running(Self.root, first: 3, last: 3)
        #expect(Self.rules([.resynchronized, .appeared(root)]).isEmpty)
        #expect(Self.rules([.resynchronized, .resynchronized]) == [.brokenResync(.markerWithoutResync)])
    }

    @Test func `an opening holds nothing to end or change`() {
        let root = Self.running(Self.root, last: 0)
        #expect(Self.rules([.exited(Self.gone(root, at: 5)), .resynchronized]) == [.notAppeared])
        #expect(Self.rules([.appeared(root), .appeared(root), .resynchronized]) == [.appearedTwice])
    }

    @Test func `a provider with exact times gives each record its own last sighting, and a later end keeps it`() {
        let early = Self.exact(Self.running(Self.root, last: 10))
        let later = Self.exact(Self.running(Self.tool, last: 20))
        var final = early
        final.exit = ProcessExit(time: Self.at(30), isExact: true)
        let events: [ProcessEvent] = [.appeared(later), .appeared(early), .resynchronized, .exited(final)]
        #expect(Self.rules(events, .demo).isEmpty)
    }

    @Test func `a subscriber that falls behind during its opening starts over with a resync`() {
        let root = Self.running(Self.root, last: 0)
        let events: [ProcessEvent] = [
            .appeared(root), Self.fellBehind(0, 10), .appeared(Self.running(Self.root, last: 10)), .resynchronized,
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `a resync too is ordered by ancestry across its moments`() {
        let root = Self.running(Self.root, last: 0)
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        let opening: [ProcessEvent] = [.appeared(root), .appeared(shell), .resynchronized]
        let run: [ProcessEvent] = [
            Self.fellBehind(0, 20), .appeared(Self.running(Self.shell, parent: Self.root, last: 12)),
            .appeared(Self.running(Self.root, last: 20)), .resynchronized,
        ]
        #expect(Self.rules(opening + run) == [.descendantFirst])
    }

    // MARK: - A run that never ended (the second check's Q4)

    @Test func `a stream that never sends the opening's marker is inside a run, and finishing it is a breach`() {
        var audit = ProcessStreamAudit(capabilities: .sampling, personUserID: Self.person)
        #expect(audit.isInsideRun)
        audit.check(.appeared(Self.running(Self.root, last: 5)))
        audit.check(.appeared(Self.running(Self.shell, parent: Self.root, last: 0)))
        #expect(audit.violations.isEmpty)
        let breach = audit.finish()
        #expect(breach?.rule == .brokenResync(.runNotEnded))
        #expect(breach?.index == 2)
        #expect(audit.violations.map(\.rule) == [.brokenResync(.runNotEnded)])
    }

    @Test func `once the marker came, finishing is no breach; a resync left open is one`() {
        var audit = ProcessStreamAudit(capabilities: .sampling, personUserID: Self.person)
        for event: ProcessEvent in [.appeared(Self.running(Self.root, last: 0)), .resynchronized] {
            audit.check(event)
        }
        #expect(!audit.isInsideRun)
        #expect(audit.finish() == nil)
        for event: ProcessEvent in [Self.fellBehind(0, 10), .appeared(Self.running(Self.root, last: 10))] {
            audit.check(event)
        }
        #expect(audit.isInsideRun)
        #expect(audit.finish()?.rule == .brokenResync(.runNotEnded))
        audit.check(.resynchronized)
        #expect(!audit.isInsideRun)
    }

    @Test func `a recorded stream is held to ending its runs only when asked`() {
        let events: [ProcessEvent] = [.appeared(Self.running(Self.root, last: 0))]
        let person = Self.person
        #expect(ProcessStreamAudit.violations(in: events, capabilities: .sampling, personUserID: person).isEmpty)
        let found = ProcessStreamAudit.violations(
            in: events,
            capabilities: .sampling,
            personUserID: person,
            finished: true
        )
        #expect(found.map(\.rule) == [.brokenResync(.runNotEnded)])
    }
}
