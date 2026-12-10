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

    /// The same process as a provider with exact times reports it: demo mode's, here.
    static func exact(_ process: ObservedProcess) -> ObservedProcess {
        var record = process
        record.source = .demo
        record.responsible = .unknown(.notReported)
        if let exit = record.exit {
            record.exit = ProcessExit(time: exit.time, isExact: true)
            record.lastSeen = exit.time
        }
        return record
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

    /// The gap a subscriber that fell behind is sent, before its resync.
    static func fellBehind(_ from: TimeInterval, _ to: TimeInterval) -> ProcessEvent {
        gap(from, to, .subscriberFellBehind)
    }

    static func rules(_ events: [ProcessEvent], _ capabilities: ProcessCapabilities = .sampling) -> [Rule] {
        ProcessStreamAudit.violations(in: events, capabilities: capabilities, personUserID: person).map(\.rule)
    }

    static let root = key(100)
    static let shell = key(200, started: 2)
    static let tool = key(300, started: 3)

    // MARK: - Streams that keep the contract

    @Test func `a sampled stream with an exec, a reused pid, a sleep, a lost span and a resync is kept`() {
        let root = Self.running(Self.root, last: 0)
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        let child = Self.running(Self.key(400, started: 4), parent: Self.shell, first: 5, last: 5)
        let reused = Self.running(Self.key(300, started: 15_000_000), parent: Self.root, first: 20, last: 20)
        let late = Self.running(Self.key(500, started: 30_000_000), parent: Self.shell, first: 40, last: 40)
        let events: [ProcessEvent] = [
            // The opening, ancestors first, and its marker.
            .appeared(root), .appeared(shell), .appeared(tool), .resynchronized,
            // The shell runs another program before its new child is reported; the tool is gone.
            .changed(Self.execed(shell, last: 5)), .appeared(child), .exited(Self.gone(tool, at: 5)),
            // Asleep until 20 s; the tool's pid has gone to a new process.
            Self.gap(6, 20), .exited(Self.gone(child, at: 20)), .appeared(reused),
            // A pass that overran: the stream simply continues.
            Self.gap(20, 25, .fellBehind),
            // The subscriber fell behind; the process on the reused pid exited in what it lost.
            Self.fellBehind(25, 40),
            .appeared(Self.running(Self.root, last: 40)), .appeared(Self.execed(shell, last: 40)), .appeared(late),
            .resynchronized, .exited(Self.gone(late, at: 45)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `after a span the provider itself lost, processes running before it are still running`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([
            .appeared(open), .resynchronized, Self.gap(5, 10, .fellBehind), .changed(Self.execed(open, last: 10)),
        ]).isEmpty)
    }

    @Test func `a resync may end, with its final record, a process it held that exited in the lost span`() {
        let kept = Self.running(Self.root, last: 0)
        let ended = Self.running(Self.tool, last: 0)
        let opening: [ProcessEvent] = [.appeared(kept), .appeared(ended), .resynchronized, Self.fellBehind(0, 20)]
        let either = [
            [.appeared(Self.running(Self.root, last: 20)), .exited(Self.gone(ended, at: 9)), .resynchronized],
            [.exited(Self.gone(ended, at: 9)), .appeared(Self.running(Self.root, last: 20)), .resynchronized],
        ] as [[ProcessEvent]]
        for run in either {
            #expect(Self.rules(opening + run).isEmpty)
            #expect(Self.rules(opening + run + [.exited(Self.gone(ended, at: 25))]) == [.afterExit])
        }
    }

    @Test func `a second fall behind voids the resync, and only the run that reaches its marker counts`() {
        let first = Self.running(Self.root, last: 0)
        let second = Self.running(Self.tool, last: 0)
        let events: [ProcessEvent] = [
            .appeared(first), .appeared(second), .resynchronized,
            Self.fellBehind(0, 10), .appeared(Self.running(Self.root, last: 10)),
            Self.fellBehind(10, 20), .appeared(Self.running(Self.root, last: 20)),
            .appeared(Self.running(Self.tool, last: 20)), .resynchronized,
            .exited(Self.gone(Self.running(Self.tool, last: 20), at: 25)),
        ]
        #expect(Self.rules(events).isEmpty)
    }

    @Test func `what a resync neither reports again nor ends exited inside its gap`() {
        let kept = Self.running(Self.root, last: 0)
        let lost = Self.running(Self.tool, last: 0)
        let resynced: [ProcessEvent] = [
            .appeared(kept), .appeared(lost), .resynchronized, Self.fellBehind(0, 10),
            .appeared(Self.running(Self.root, last: 10)), .resynchronized,
        ]
        #expect(Self.rules(resynced).isEmpty)
        #expect(Self.rules(resynced + [.exited(Self.gone(lost, at: 20))]) == [.afterExit])
    }

    @Test func `a pid that went to a new process while the subscriber was behind is not in use twice`() {
        let old = Self.running(Self.tool, last: 0)
        let new = Self.running(Self.key(300, started: 9_000_000), first: 9, last: 10)
        let events: [ProcessEvent] = [
            .appeared(old), .resynchronized, Self.fellBehind(0, 10), .appeared(new), .resynchronized,
        ]
        #expect(Self.rules(events).isEmpty)
        let both: [ProcessEvent] = [
            .appeared(old), .resynchronized, Self.fellBehind(0, 10), .appeared(new),
            .appeared(Self.running(Self.tool, last: 10)), .resynchronized,
        ]
        #expect(Self.rules(both) == [.pidInUse])
    }

    @Test func `the same stream checked event by event finds the same violations`() {
        let open = Self.running(Self.tool, last: 10)
        let earlier = Self.gone(Self.running(Self.tool, last: 8), at: 15)
        let events: [ProcessEvent] = [
            .appeared(open),
            .resynchronized,
            Self.gap(5, 20),
            .appeared(open),
            .exited(earlier),
        ]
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
            in: [.appeared(open), .appeared(open), .resynchronized, Self.gap(0, 10), Self.gap(5, 20)],
            capabilities: .sampling,
            personUserID: Self.person
        )
        #expect(found.map(\.index) == [1, 4])
        #expect(found.map(\.rule) == [.appearedTwice, .timeWentBack(.gapBeforeEarlierMoment)])
        #expect(found.map(\.process) == [Self.tool, nil])
    }

    // MARK: - One life per key

    @Test func `a change or an exit before the process appeared breaks a rule`() {
        #expect(Self.rules([.resynchronized, .changed(Self.running(Self.tool, last: 0))]) == [.notAppeared])
        #expect(Self.rules([.resynchronized, .exited(Self.gone(Self.running(Self.tool, last: 0), at: 5))]) == [
            .notAppeared,
        ])
        let stranger = Self.gone(Self.running(Self.tool, last: 0), at: 5)
        #expect(Self.rules([Self.fellBehind(0, 10), .exited(stranger), .resynchronized]) == [.notAppeared])
    }

    @Test func `anything reported for a process after its exit breaks a rule, and does not bring it back`() {
        let open = Self.running(Self.tool, last: 0)
        let exited = ProcessEvent.exited(Self.gone(open, at: 5))
        #expect(Self.rules([.appeared(open), .resynchronized, exited, .changed(Self.execed(open, last: 6))]) == [
            .afterExit,
        ])
        let again: [ProcessEvent] = [
            .appeared(open), .resynchronized, exited, .appeared(Self.running(Self.tool, last: 6)),
            .changed(Self.execed(open, last: 7)),
        ]
        #expect(Self.rules(again) == [.afterExit, .afterExit])
    }

    @Test func `a second appearance of a running process breaks a rule, after a gap that starts no resync too`() {
        let open = Self.running(Self.tool, last: 0)
        #expect(Self.rules([.appeared(open), .resynchronized, .appeared(Self.running(Self.tool, last: 5))]) == [
            .appearedTwice,
        ])
        for reason in GapReason.allCases where !reason.startsResync {
            let events: [ProcessEvent] = [
                .appeared(open), .resynchronized,
                Self.gap(1, 5, reason),
                .appeared(Self.running(Self.tool, last: 5)),
            ]
            #expect(Self.rules(events) == [.appearedTwice])
        }
        let twiceInRun: [ProcessEvent] = [
            .appeared(open), .resynchronized, Self.fellBehind(0, 5), .appeared(open), .appeared(open), .resynchronized,
        ]
        #expect(Self.rules(twiceInRun) == [.appearedTwice])
    }

    @Test func `a pid reported for a new process before the old one exited breaks a rule`() {
        let old = Self.running(Self.tool, last: 0)
        let new = Self.running(Self.key(300, started: 9_000_000), first: 9, last: 9)
        #expect(Self.rules([.appeared(old), .appeared(new)]) == [.pidInUse])
        #expect(Self.rules([.appeared(old), .resynchronized, .appeared(new)]) == [.pidInUse])
        #expect(Self.rules([.appeared(old), .resynchronized, .exited(Self.gone(old, at: 9)), .appeared(new)]).isEmpty)
    }

    @Test func `more running processes than one stream may report breaks a rule`() {
        let limit = ProviderStream.openRecordLimit
        let atLimit = (0 ..< limit).map { ProcessEvent.appeared(Self.running(Self.key(Int32(1000 + $0)), last: 0)) }
        #expect(Self.rules(atLimit + [.resynchronized]).isEmpty)
        let found = ProcessStreamAudit.violations(
            in: atLimit + [.resynchronized, .appeared(Self.running(Self.key(Int32(1000 + limit)), first: 5, last: 5))],
            capabilities: .sampling,
            personUserID: Self.person
        )
        #expect(found.map(\.rule) == [.tooManyRunning])
        #expect(found.map(\.index) == [limit + 1])
    }
}
