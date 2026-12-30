// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The cases a silent stream is not quiet in beyond a stuck look: turned on with no look since, a look that stopped at
/// a cap, and the fork watch's time held back up to a switch-off (the review of M2-00's sixth part, F4 and F5).
extension SamplingStatusTests {
    @Test func `turned on, a first look that has not begun says so, and is overdue from the switch-on`() {
        var driver = CoreDriver()
        let tool = Fixture.facts(Fixture.key(40, started: 3))
        driver.core.noteTurnedOn(at: .seconds(3))
        let early = driver.core.status(at: .seconds(4), isOn: true, looksCompleted: 0)
        #expect(early.turnedOnSince == Fixture.at(3))
        #expect(!early.isOverdue)
        let waiting = driver.core.status(at: .milliseconds(9300), isOn: true, looksCompleted: 0)
        #expect(waiting.turnedOnSince == Fixture.at(3))
        #expect(waiting.overdueSince == Fixture.at(9.25))
        driver.look(at: 9.3, [tool])
        let looked = driver.core.status(at: .milliseconds(9310), isOn: true, looksCompleted: 1)
        #expect(looked.turnedOnSince == nil)
        #expect(!looked.isOverdue)
    }

    @Test func `turned on again, the status says so until a look begun after the switch-on completes`() {
        var driver = CoreDriver()
        let tool = Fixture.facts(Fixture.key(40, started: 3))
        driver.core.noteTurnedOn(at: .zero)
        driver.look(at: 0, [tool])
        #expect(driver.core.status(at: .milliseconds(10), isOn: true, looksCompleted: 1).turnedOnSince == nil)
        // A look begun before the switch-off returns after the switch-on: it does not count.
        guard let plan = driver.core.beginLook(at: .seconds(5)) else {
            Issue.record("The look at 5 s was refused")
            return
        }
        driver.core.switchOff(at: .seconds(6))
        driver.core.switchOn(at: .seconds(7))
        _ = driver.core.completeLook(plan, read: Self.read(
            [ProcessReading(pid: 40, facts: .success(tool))],
            sockets: [tool.key: .complete([])]
        ), signatures: [:])
        driver.core.endLook(at: .seconds(8))
        let turnedOn = driver.core.status(at: .seconds(8), isOn: true, looksCompleted: 2)
        #expect(turnedOn.turnedOnSince == Fixture.at(7))
        #expect(turnedOn.latestCompletedLook == Fixture.at(5))
        #expect(!turnedOn.isOverdue && !turnedOn.latestLookFailed)
        // The next look sends the gap for the time it was off, and then nothing is owed.
        var subscriber = ProcessSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        driver.look(at: 10, [tool])
        let gap = subscriber.take(from: &driver).first
        #expect(gap == ObservationGap(from: Fixture.at(5), to: Fixture.at(10), reason: .switchedOff).map { .gap($0) })
        #expect(driver.core.status(at: .milliseconds(10010), isOn: true, looksCompleted: 3).turnedOnSince == nil)
    }

    @Test func `a look that stopped at a cap says so, until a look that did not`() {
        var driver = CoreDriver()
        let shell = Fixture.facts(Fixture.key(10))
        driver.look(at: 0, [shell])
        var subscriber = ProcessSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        let reading = ProcessReading(pid: 10, facts: .success(shell))
        // The look at 5 s reads a process list cut at its cap.
        guard let cut = driver.core.beginLook(at: .seconds(5)) else {
            Issue.record("The look at 5 s was refused")
            return
        }
        var read = Self.read([reading], sockets: [shell.key: .complete([])])
        read.processes = read.processes.map { scan in
            var scan = scan
            scan.list = ProcessList(processes: scan.list.processes, isComplete: false)
            return scan
        }
        _ = driver.core.completeLook(cut, read: read, signatures: [:])
        driver.core.endLook(at: .milliseconds(5010))
        #expect(driver.core.status(at: .milliseconds(5010), isOn: true, looksCompleted: 2).latestLookHitCap)
        // The next look sends the gap the cap owed, and says nothing more.
        driver.look(at: 10, [shell])
        let gap = subscriber.take(from: &driver).first
        #expect(gap == ObservationGap(from: Fixture.at(5), to: Fixture.at(10), reason: .fellBehind).map { .gap($0) })
        #expect(!driver.core.status(at: .milliseconds(10010), isOn: true, looksCompleted: 3).latestLookHitCap)
        // A look that stopped at the sockets' cap says so too.
        guard let capped = driver.core.beginLook(at: .seconds(15)) else {
            Issue.record("The look at 15 s was refused")
            return
        }
        _ = driver.core.completeLook(capped, read: Self.read(
            [reading],
            sockets: [shell.key: .stoppedAtCap([])]
        ), signatures: [:])
        driver.core.endLook(at: .milliseconds(15010))
        #expect(driver.core.status(at: .milliseconds(15010), isOn: true, looksCompleted: 4).latestLookHitCap)
    }

    /// What the look at 5 s left unread stayed so until the look at 10 s, but no gap starts before a round's events. So
    /// while the fork watch is at work the gap says a part of that time (connections/sampling.md §5).
    @Test(arguments: [(Double?.none, 5.0), (9.9, 9.9)])
    func `the gap that a look at its cap owes reaches back only to the latest round`(round: Double?, from: Double) {
        let shell = SamplingCoreForkWatchTests.shell
        let watch = ScriptedForkWatch(alive: [shell])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        driver.look(at: 5, [Fixture.facts(shell)], sockets: [shell: .stoppedAtCap([])])
        if let round {
            let world = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell)]))
            #expect(driver.round(at: round, processes: world, watch: watch, notices: [.forked(shell)]) != nil)
        }
        driver.look(at: 10, [Fixture.facts(shell)])
        let gaps = subscriber.take(from: &driver).compactMap(\.reportedGap)
        #expect(gaps == [ObservationGap(from: Fixture.at(from), to: Fixture.at(10), reason: .fellBehind)]
            .compactMap(\.self))
    }

    @Test func `a look that begins late reads behind while it is under way, until it completes and sends its gap`() {
        var driver = CoreDriver()
        let tool = Fixture.facts(Fixture.key(40, started: 3))
        driver.core.noteTurnedOn(at: .zero)
        driver.look(at: 0, [tool])
        var subscriber = ProcessSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        // Not woken in time: behind from 6.25 s, nothing under way.
        let waiting = driver.core.status(at: .seconds(7), isOn: true, looksCompleted: 1)
        #expect(waiting.overdueSince == Fixture.at(6.25))
        #expect(waiting.lookUnderWaySince == nil && !waiting.lookUnderWayIsLate)
        // The late look begins: it is not overdue by its own time, but it owes the gap, so it still reads behind.
        guard let plan = driver.core.beginLook(at: .seconds(7)) else {
            Issue.record("The look at 7 s was refused")
            return
        }
        let underWay = driver.core.status(at: .milliseconds(7100), isOn: true, looksCompleted: 1)
        #expect(underWay.lookUnderWaySince == Fixture.at(7))
        #expect(!underWay.isOverdue)
        #expect(underWay.lookUnderWayIsLate)
        // Stuck in its reads past its own time: overdue from that time, and still late.
        let stuck = driver.core.status(at: .seconds(14), isOn: true, looksCompleted: 1)
        #expect(stuck.overdueSince == Fixture.at(13.25))
        #expect(stuck.lookUnderWayIsLate)
        _ = driver.core.completeLook(plan, read: Self.read(
            [ProcessReading(pid: 40, facts: .success(tool))],
            sockets: [tool.key: .complete([])]
        ), signatures: [:])
        driver.core.endLook(at: .seconds(14))
        // Its gap is sent. It ran past its own time too, so the next look owes a gap for that: still behind.
        let done = driver.core.status(at: .seconds(14), isOn: true, looksCompleted: 2)
        #expect(!done.lookUnderWayIsLate && done.lookUnderWaySince == nil)
        #expect(done.overdueSince == Fixture.at(13.25))
        let gap = subscriber.take(from: &driver).first
        #expect(gap == ObservationGap(from: Fixture.at(0), to: Fixture.at(7), reason: .notRunning).map { .gap($0) })
    }

    @Test(arguments: [true, false])
    func `a look a round held past its slot's tolerance sends its gap as a fall behind`(heldLook: Bool) {
        let shell = SamplingCoreForkWatchTests.shell
        let child = SamplingCoreForkWatchTests.child
        let watch = ScriptedForkWatch(alive: [shell, child])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        var subscriber = ProcessSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        // A fork just before the look's slot; the round's reads return only at 12 s. When the look comes due at 5 s
        // during the round, its begin is refused and it waits; otherwise no look came due until the round had ended.
        // The core itself notes the wait, with no clock and no waiting in the test (the review's T8).
        let world = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell), Fixture.facts(child, parent: shell)]))
        let round = driver.round(
            at: 4.99,
            processes: world,
            watch: watch,
            notices: [.forked(shell)],
            endedAt: 12,
            lookTriesAt: heldLook ? 5 : nil
        )
        #expect(round?.outcome.processEvents.map(\.summary) == ["appeared 11"])
        driver.look(at: 12, [Fixture.facts(shell), Fixture.facts(child, parent: shell)])
        let gaps = subscriber.take(from: &driver).compactMap(\.reportedGap)
        // The gap starts at the round, which sent events, and its reason is the round's holding the look, when it did.
        let reason: GapReason = heldLook ? .fellBehind : .notRunning
        #expect(gaps == [ObservationGap(from: Fixture.at(4.99), to: Fixture.at(12), reason: reason)].compactMap(\.self))
    }

    @Test func `a look waits for a round only when it is due while the round is under way`() {
        let shell = SamplingCoreForkWatchTests.shell
        let watch = ScriptedForkWatch(alive: [shell])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        driver.core.noteForkNotices(ForkNotices(notices: [.forked(shell)], dropped: 0))
        guard driver.core.beginWatchRound(at: .seconds(4)) != nil else {
            Issue.record("The fork asked for no round")
            return
        }
        // Not yet due: refused, and not waiting.
        #expect(driver.core.beginLook(at: .milliseconds(4500)) == nil)
        #expect(!driver.core.lookWaitsForRound)
        // Due at 5 s: refused while the round is under way, and waiting for it.
        #expect(driver.core.beginLook(at: .seconds(5)) == nil)
        #expect(driver.core.lookWaitsForRound)
    }

    @Test func `the reading is the first state that holds, and a late look under way reads behind, not on schedule`() {
        var driver = CoreDriver()
        driver.core.noteTurnedOn(at: .zero)
        driver.look(at: 0, [Fixture.facts(Fixture.key(40, started: 3))])
        let quiet = driver.core.status(at: .milliseconds(10), isOn: true, looksCompleted: 1)
        #expect(quiet.reading == .quiet)
        func reading(_ change: (inout SamplingStatus) -> Void) -> SamplingStatus.Reading {
            var status = quiet
            change(&status)
            return status.reading
        }
        #expect(reading { $0.turnedOnSince = Fixture.at(0) } == .starting)
        #expect(reading { $0.latestLookHitCap = true; $0.turnedOnSince = Fixture.at(0) } == .behindCap)
        #expect(reading { $0.latestLookFailed = true; $0.latestLookHitCap = true } == .notObserving)
        // A late look under way is not overdue by its own time, and is behind.
        #expect(reading { $0.lookUnderWaySince = Fixture.at(7); $0.lookUnderWayIsLate = true } == .behind)
        #expect(reading { $0.overdueSince = Fixture.at(6.25); $0.latestLookFailed = true } == .behind)
        // Overdue with a look or a round under way is stuck, a late look among them.
        #expect(reading {
            $0.overdueSince = Fixture.at(13.25); $0.lookUnderWaySince = Fixture.at(7); $0.lookUnderWayIsLate = true
        } == .stuck)
        #expect(reading { $0.overdueSince = Fixture.at(6.25); $0.roundUnderWaySince = Fixture.at(4.99) } == .stuck)
        #expect(reading { $0.isOn = false; $0.overdueSince = Fixture.at(6.25) } == .off)
    }

    @Test func `turned off while notices wait for budget, the time they waited is counted`() {
        let budget = WatchBudget(perSecond: 10, burst: 100, reserve: 0, perRound: 13)
        var driver = CoreDriver(forkWatch: ForkWatchState(budget: budget))
        driver.core.forkWatch.budget.spend(100, at: .zero)
        let taken = driver.core.takesNotices(at: .milliseconds(200), waiting: true)
        #expect(!taken)
        driver.core.switchOff(at: .milliseconds(700))
        let off = driver.core.status(at: .milliseconds(700), isOn: false, looksCompleted: 0)
        #expect(off.noticesHeldBackSince == nil)
        #expect(off.forkWatch.noticesHeldBack == 1)
        #expect(off.forkWatch.noticesHeldBackFor == .milliseconds(500))
    }
}
