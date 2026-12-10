// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// Each rule of the stream contract, kept by one stream and broken by another.
struct ProcessStreamAuditTests {
    typealias Rule = ProcessStreamAudit.Rule

    /// The account the sample person's processes run as.
    static let person: UInt32 = 501

    /// A moment `seconds` after the samples' first sighting.
    static func at(_ seconds: TimeInterval) -> Date {
        Sample.seen.addingTimeInterval(seconds)
    }

    /// The key of a process that started `started` microseconds after the samples' parent.
    static func key(_ pid: Int32, started: Int64 = 1) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: Sample.parent.startMicroseconds + started)
    }

    /// One of the person's processes as the sampling scanner reports it while it runs.
    static func running(
        _ key: ProcessKey,
        parent: ProcessKey? = nil,
        first: TimeInterval = 0,
        last: TimeInterval
    ) -> ObservedProcess {
        var process = Sample.ownProcess
        process.key = key
        process.parent = parent.map { .known($0) } ?? .unknown(.notReported)
        process.firstSeen = at(first)
        process.lastSeen = at(last)
        return process
    }

    /// The same process as the sampling scanner ends it: found gone at a later pass.
    static func gone(_ process: ObservedProcess, at exit: TimeInterval) -> ObservedProcess {
        Sample.exited(process, at: at(exit), isExact: false)
    }

    /// The same process after it replaced its program.
    static func execed(_ process: ObservedProcess, last: TimeInterval) -> ObservedProcess {
        var changed = process
        changed.executablePath = .known(ObservedString("/opt/example/bin/example-tool"))
        changed.name = .known(ObservedString("example-tool"))
        changed.lastSeen = at(last)
        return changed
    }

    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason = .notRunning) -> ProcessEvent {
        .gap(ObservationGap(from: at(from), to: at(to), reason: reason)!)
    }

    static func rules(_ events: [ProcessEvent], _ capabilities: ProcessCapabilities = .sampling) -> [Rule] {
        ProcessStreamAudit.violations(in: events, capabilities: capabilities, personUserID: person).map(\.rule)
    }

    static let root = key(100)
    static let shell = key(200, started: 2)
    static let tool = key(300, started: 3)

    // MARK: - Streams that keep the contract

    @Test func `a sampled stream with an exec, a reused pid, a sleep and a subscriber that fell behind is kept`() {
        let root = Self.running(Self.root, last: 0)
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        let child = Self.running(Self.key(400, started: 4), parent: Self.shell, first: 5, last: 5)
        let reused = Self.running(Self.key(300, started: 15_000_000), parent: Self.root, first: 20, last: 20)
        let late = Self.running(Self.key(500, started: 30_000_000), parent: Self.shell, first: 40, last: 40)
        let events: [ProcessEvent] = [
            // The first pass, ancestors first.
            .appeared(root), .appeared(shell), .appeared(tool),
            // The shell runs another program before its new child is reported; the tool is gone.
            .changed(Self.execed(shell, last: 5)), .appeared(child), .exited(Self.gone(tool, at: 5)),
            // Asleep until 20 s; the tool's pid has gone to a new process.
            Self.gap(6, 20), .exited(Self.gone(child, at: 20)), .appeared(reused),
            // The subscriber fell behind; the process on the reused pid exited in what it lost.
            Self.gap(21, 40, .fellBehind),
            .appeared(Self.running(Self.root, last: 40)), .appeared(Self.execed(shell, last: 40)), .appeared(late),
            .exited(Self.gone(late, at: 45)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `the same stream checked event by event finds the same violations`() {
        let open = Self.running(Self.tool, last: 10)
        let earlier = Self.gone(Self.running(Self.tool, last: 8), at: 15)
        let events: [ProcessEvent] = [.appeared(open), Self.gap(5, 20), .appeared(open), .exited(earlier)]
        var audit = ProcessStreamAudit(capabilities: .sampling, personUserID: Self.person)
        for event in events {
            audit.check(event)
        }
        let whole = ProcessStreamAudit.violations(in: events, capabilities: .sampling, personUserID: Self.person)
        #expect(audit.violations == whole)
        #expect(whole.count >= 4)
    }

    @Test func `a violation says where it is, which rule it breaks and which process it reports`() {
        let open = Self.running(Self.tool, last: 0)
        let found = ProcessStreamAudit.violations(
            in: [.appeared(open), .appeared(open), Self.gap(0, 10), Self.gap(5, 20)],
            capabilities: .sampling,
            personUserID: Self.person
        )
        #expect(found.map(\.index) == [1, 3])
        #expect(found.map(\.rule) == [.appearedTwice, .gapsOverlap])
        #expect(found.map(\.process) == [Self.tool, nil])
    }

    // MARK: - Each rule broken

    @Test func `a change or an exit before the process appeared breaks a rule`() {
        #expect(Self.rules([.changed(Self.running(Self.tool, last: 0))]) == [.notAppeared])
        #expect(Self.rules([.exited(Self.gone(Self.running(Self.tool, last: 0), at: 5))]) == [.notAppeared])
    }

    @Test func `anything reported for a process after its exit breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        let exited = ProcessEvent.exited(Self.gone(open, at: 5))
        #expect(Self.rules([.appeared(open), exited, .changed(Self.execed(open, last: 6))]) == [.afterExit])
        #expect(Self.rules([.appeared(open), exited, .appeared(Self.running(Self.tool, last: 6))]) == [.afterExit])
    }

    @Test func `a second appearance of a running process breaks a rule, even after a gap that lost nothing`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(open), .appeared(Self.running(Self.tool, last: 5))]) == [.appearedTwice])
        #expect(Self.rules([.appeared(open), Self.gap(1, 5), .appeared(Self.running(Self.tool, last: 5))]) == [
            .appearedTwice,
        ])
    }

    @Test func `a running record with an exit, or a final record without one, breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(Self.gone(open, at: 5))]) == [.exitMismatch])
        #expect(Self.rules([.appeared(open), .exited(Self.running(Self.tool, last: 5))]) == [.exitMismatch])
        #expect(Self.rules([.appeared(open), .changed(Self.gone(Self.execed(open, last: 4), at: 4))]) == [
            .exitMismatch,
        ])
    }

    @Test func `a record first seen after it was last seen, or last seen after its exit, breaks a rule`() {
        #expect(Self.rules([.appeared(Self.running(Self.tool, first: 10, last: 5))]) == [.timesOutOfOrder])
        let events: [ProcessEvent] = [
            .appeared(Self.running(Self.tool, last: 0)), .exited(Self.gone(Self.running(Self.tool, last: 20), at: 10)),
        ]
        #expect(Self.rules(events) == [.timesOutOfOrder])
    }

    @Test func `a last sighting earlier than one already reported breaks a rule`() {
        let events: [ProcessEvent] = [
            .appeared(Self.running(Self.tool, last: 10)), .exited(Self.gone(Self.running(Self.tool, last: 5), at: 20)),
        ]
        #expect(Self.rules(events) == [.lastSeenWentBack])
    }

    @Test func `a first sighting or a parent that changes breaks a rule`() {
        let open = Self.running(Self.tool, parent: Self.shell, last: 0)
        var later = Self.execed(open, last: 5)
        later.firstSeen = Self.at(-1)
        #expect(Self.rules([.appeared(open), .changed(later)]) == [.firstSightChanged])

        var adopted = Self.execed(open, last: 5)
        adopted.parent = .known(ProcessKey(pid: 1, startMicroseconds: 1))
        #expect(Self.rules([.appeared(open), .changed(adopted)]) == [.firstSightChanged])
    }

    @Test func `a change that changes nothing but the last sighting breaks a rule`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(open), .changed(Self.running(Self.tool, last: 5))]) == [.heartbeat])
        #expect(Self.rules([.appeared(open), .changed(open)]) == [.heartbeat])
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

    @Test func `a pid reported for a new process before the old one exited breaks a rule`() {
        let old = Self.running(Self.tool, last: 0)
        let new = Self.running(Self.key(300, started: 9_000_000), first: 9, last: 9)
        #expect(Self.rules([.appeared(old), .appeared(new)]) == [.pidInUse])
        #expect(Self.rules([.appeared(old), .exited(Self.gone(old, at: 9)), .appeared(new)]).isEmpty)
    }

    @Test func `within one pass, a process reported after one of its descendants breaks a rule`() {
        let root = Self.running(Self.root, last: 0)
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        #expect(Self.rules([.appeared(shell), .appeared(root)]) == [.descendantFirst])
        #expect(Self.rules([.appeared(root), .appeared(tool), .appeared(shell)]) == [.descendantFirst])

        // A grandparent's exec after its grandchild's change, with the parent between them only in the table.
        let opening: [ProcessEvent] = [.appeared(root), .appeared(shell), .appeared(tool)]
        let pass: [ProcessEvent] = [.changed(Self.execed(tool, last: 5)), .changed(Self.execed(root, last: 5))]
        #expect(Self.rules(opening + pass) == [.descendantFirst])
    }

    @Test func `an exec reported after the children it started breaks a rule`() {
        let shell = Self.running(Self.shell, last: 0)
        let child = Self.running(Self.tool, parent: Self.shell, first: 5, last: 5)
        #expect(Self.rules([.appeared(shell), .changed(Self.execed(shell, last: 5)), .appeared(child)]).isEmpty)
        #expect(Self.rules([.appeared(shell), .appeared(child), .changed(Self.execed(shell, last: 5))]) == [
            .descendantFirst,
        ])
    }

    @Test func `the order of ancestors holds within a pass, not across passes or a gap`() {
        let child = Self.running(Self.tool, parent: Self.shell, last: 0)
        let parentLater = Self.running(Self.shell, first: 5, last: 5)
        #expect(Self.rules([.appeared(child), .appeared(parentLater)]).isEmpty)
        let afterGap = Self.running(Self.shell, first: 0, last: 0)
        #expect(Self.rules([.appeared(child), Self.gap(0, 0), .appeared(afterGap)]).isEmpty)
    }

    @Test func `a gap that starts before the previous one ended breaks a rule`() {
        #expect(Self.rules([Self.gap(0, 10), Self.gap(5, 20)]) == [.gapsOverlap])
        #expect(Self.rules([Self.gap(10, 20), Self.gap(0, 5)]) == [.gapsOverlap])
        #expect(Self.rules([Self.gap(0, 10), Self.gap(10, 20)]).isEmpty)
    }

    @Test func `a gap sent after the stream reported a later moment breaks a rule`() {
        #expect(Self.rules([.appeared(Self.running(Self.tool, first: 20, last: 20)), Self.gap(10, 30)]) == [
            .gapSentLate,
        ])
    }

    @Test func `a moment reported after a gap but before the gap ended breaks a rule`() {
        #expect(Self.rules([Self.gap(0, 30), .appeared(Self.running(Self.tool, first: 20, last: 20))]) == [
            .observedBeforeGapEnded,
        ])
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(open), Self.gap(1, 30), .exited(Self.gone(open, at: 20))]) == [
            .observedBeforeGapEnded,
        ])
    }

    // MARK: - After falling behind

    @Test func `after falling behind, a process reported again reads as a change and one left out has exited`() {
        let kept = Self.running(Self.root, last: 0)
        let lost = Self.running(Self.tool, last: 0)
        let keptAgain = Self.running(Self.root, last: 10)
        let resynced: [ProcessEvent] = [
            .appeared(kept), .appeared(lost), Self.gap(1, 10, .fellBehind), .appeared(keptAgain),
            .exited(Self.gone(keptAgain, at: 15)),
        ]
        #expect(Self.rules(resynced).isEmpty)
        #expect(Self.rules(resynced + [.exited(Self.gone(lost, at: 20))]) == [.afterExit])
    }

    @Test func `a pid that went to a new process while the subscriber was behind is not in use twice`() {
        let old = Self.running(Self.tool, last: 0)
        let new = Self.running(Self.key(300, started: 9_000_000), first: 9, last: 10)
        let events: [ProcessEvent] = [.appeared(old), Self.gap(1, 10, .fellBehind), .appeared(new)]
        #expect(Self.rules(events).isEmpty)
        #expect(Self.rules(events + [.appeared(Self.running(Self.tool, last: 10))]) == [.afterExit])
    }
}
