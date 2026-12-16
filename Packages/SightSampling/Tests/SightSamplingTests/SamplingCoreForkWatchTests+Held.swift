// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// What holds rounds and notices back: after a look that did not complete, no round runs until a look completes, so
/// the look that completes states one gap over the failure and the notices are served after it; and notices left with
/// the watch for want of budget are counted, with how long they waited (architecture §16.9).
extension SamplingCoreForkWatchTests {
    static func gap(_ from: TimeInterval, _ to: TimeInterval) -> ObservationGap? {
        ObservationGap(from: Fixture.at(from), to: Fixture.at(to), reason: .sourceFailed)
    }

    static var shellAndChild: [ProcessFacts] {
        [Fixture.facts(shell), Fixture.facts(child, parent: shell)]
    }

    /// Nothing may begin a round while rounds wait for a look: not the notices, not a poll, not a process to watch.
    static func expectNoRound(
        _ driver: inout CoreDriver,
        at moments: [Double],
        watch: ScriptedForkWatch,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let world = ScriptedProcesses(list: Fixture.list(shellAndChild))
        for seconds in moments {
            let taken = driver.core.takesNotices(at: CoreDriver.elapsed(seconds), waiting: true)
            #expect(!taken, "the notices are left with the watch", sourceLocation: sourceLocation)
            #expect(driver.core.nextWatchDue(noticesWaiting: true) == nil, sourceLocation: sourceLocation)
            // Notices handed to the core all the same wait there.
            let round = driver.round(
                at: seconds,
                processes: world,
                watch: watch,
                notices: [.forked(shell), .execed(shell)]
            )
            #expect(round == nil, "a round at \(seconds) s", sourceLocation: sourceLocation)
        }
    }

    @Test func `after a failed look no round runs until a look completes, which states one gap, then the notices`() {
        let watch = ScriptedForkWatch(alive: [Self.shell, Self.child])
        var driver = Self.watchingShell(watch)
        var processes = ProcessSubscriber(1, in: &driver)
        var connections = ConnectionSubscriber(2, in: &driver)
        processes.take(from: &driver)
        connections.take(from: &driver)
        driver.look(at: 5, [Fixture.facts(Self.shell)])
        #expect(!driver.core.roundsWaitForLook)
        let failed = driver.failedLook(at: 10)
        #expect(failed?.outcome.isCompleted == false)
        #expect(driver.core.roundsWaitForLook)
        let rounds = driver.core.forkWatch.counts.rounds
        // The shell forks while the look's list could not be read: no round, and no poll timer.
        Self.expectNoRound(&driver, at: [10.02, 12, 14.99], watch: watch)
        #expect(driver.core.forkWatch.counts.rounds == rounds)
        // Left with the watch because a look failed, not for want of budget.
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 0)
        let back = driver.look(at: 15, Self.shellAndChild)
        #expect(!driver.core.roundsWaitForLook)
        #expect(back?.outcome.processEvents.map(\.summary) == ["gap sourceFailed", "appeared 11"])
        #expect(back?.outcome.processEvents.first == Self.gap(5, 15).map { .gap($0) })
        #expect(back?.outcome.connectionEvents == Self.gap(5, 15).map { [.gap($0)] })
        // The notices are served after the look: the round reads the shell again, which ran another program since.
        let world = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(Self.shell, program: "example-b"),
            Fixture.facts(Self.child, parent: Self.shell),
        ]))
        let taken = driver.core.takesNotices(at: CoreDriver.elapsed(15.001), waiting: true)
        #expect(taken)
        let served = driver.round(at: 15.001, processes: world, watch: watch)
        #expect(served?.outcome.processEvents.map(\.summary) == ["changed 10"])
        #expect(driver.core.forkWatch.counts.rounds == rounds + 1)
        let told = processes.take(from: &driver)
        #expect(told.map(\.summary) == ["gap sourceFailed", "appeared 11", "changed 10"])
        // The look of 5 s and the look of 15 s each say they completed; the failed look of 10 s does not.
        #expect(connections.take(from: &driver).map(\.summary) == ["looked", "gap sourceFailed", "looked"])
        #expect(processes.audit.violations.isEmpty, "\(processes.audit.violations)")
        #expect(connections.audit.violations.isEmpty, "\(connections.audit.violations)")
    }

    @Test func `looks that fail again and again run no round, not even a poll; the gap starts at the latest round`() {
        let watch = ScriptedForkWatch(alive: [Self.shell, Self.child])
        var driver = Self.watchingShell(watch)
        var processes = ProcessSubscriber(1, in: &driver)
        processes.take(from: &driver)
        driver.look(at: 5, [Fixture.facts(Self.shell)])
        // A round just before the failure finds a child, which is then polled every 2 ms.
        let world = ScriptedProcesses(list: Fixture.list(Self.shellAndChild))
        let found = driver.round(at: 9.5, processes: world, watch: watch, notices: [.forked(Self.shell)])
        #expect(found?.outcome.processEvents.map(\.summary) == ["appeared 11"])
        #expect(driver.core.forkWatch.polled[Self.child] != nil)
        let counts = driver.core.forkWatch.counts
        for seconds in [10.0, 15, 20] {
            driver.failedLook(at: seconds)
            Self.expectNoRound(&driver, at: [seconds + 0.012, seconds + 0.02, seconds + 2], watch: watch)
        }
        #expect(driver.core.forkWatch.counts.rounds == counts.rounds)
        #expect(driver.core.forkWatch.counts.polls == counts.polls)
        #expect(driver.core.forkWatch.counts.reads == counts.reads)
        // The child exited meanwhile, unseen.
        let back = driver.look(at: 25, [Fixture.facts(Self.shell)])
        #expect(back?.outcome.processEvents.map(\.summary) == ["gap sourceFailed", "exited 11"])
        #expect(back?.outcome.processEvents.first == Self.gap(9.5, 25).map { .gap($0) })
        #expect(back?.outcome.connectionEvents.first == Self.gap(9.5, 25).map { .gap($0) })
        #expect(driver.core.nextWatchDue() != nil, "the notices that waited ask for a round")
        let after = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell)]))
        #expect(driver.round(at: 25.001, processes: after, watch: watch) != nil)
        processes.take(from: &driver)
        #expect(processes.audit.violations.isEmpty, "\(processes.audit.violations)")
    }

    /// A round never runs during a look: a look that comes due during a round waits for it, so the round's events are
    /// sent before the look begins. If that look fails, the round is the latest before the failure, and the gap the
    /// next completed look states starts at the round's moment.
    @Test func `a round under way when a look comes due ends first; if that look fails, the gap starts at the round`() {
        let watch = ScriptedForkWatch(alive: [Self.shell, Self.child])
        var driver = Self.watchingShell(watch)
        var processes = ProcessSubscriber(1, in: &driver)
        processes.take(from: &driver)
        driver.core.noteForkNotices(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let plan = driver.core.beginWatchRound(at: CoreDriver.elapsed(4.99)) else {
            Issue.record("The round on the fork was refused")
            return
        }
        #expect(driver.core.beginLook(at: .seconds(5)) == nil, "the look waits for the round")
        let world = ScriptedProcesses(list: Fixture.list(Self.shellAndChild))
        let read = WatchRoundReading.read(plan, processes: world, sockets: LimitedSockets([:]), watch: watch)
        let round = driver.core.completeWatchRound(
            plan,
            read: read,
            signatures: [:],
            endedAt: .seconds(5),
            heldLook: true
        )
        #expect(round.outcome.processEvents.map(\.summary) == ["appeared 11"])
        driver.failedLook(at: 5.001)
        #expect(driver.core.roundsWaitForLook)
        Self.expectNoRound(&driver, at: [5.02, 7], watch: watch)
        let back = driver.look(at: 10, Self.shellAndChild)
        #expect(back?.outcome.processEvents == Self.gap(4.99, 10).map { [.gap($0)] })
        #expect(back?.outcome.connectionEvents == Self.gap(4.99, 10).map { [.gap($0)] })
        #expect(driver.round(at: 10.001, processes: world, watch: watch) != nil)
        processes.take(from: &driver)
        #expect(processes.audit.violations.isEmpty, "\(processes.audit.violations)")
    }

    @Test func `notices left with the watch for want of budget are counted once until taken, and how long they wait`() {
        // A round costs 30 and a fork's listing and read 5: the provider takes notices once 35 are held.
        var driver = CoreDriver(forkWatch: ForkWatchState(budget: WatchBudget(
            perSecond: 100,
            burst: 60,
            reserve: 0,
            perRound: 30
        )))
        // Whether the provider takes the notices at `elapsed`, as it asks before each round.
        func takes(_ elapsed: Duration, waiting: Bool = true) -> Bool {
            driver.core.takesNotices(at: elapsed, waiting: waiting)
        }
        driver.core.forkWatch.budget.spend(50, at: .zero)
        #expect(!takes(.milliseconds(100)))
        #expect(!takes(.milliseconds(200)))
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 1)
        #expect(driver.core.forkWatch.counts.noticesHeldBackFor == .zero)
        #expect(takes(.milliseconds(250)))
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 1)
        #expect(driver.core.forkWatch.counts.noticesHeldBackFor == .milliseconds(150))
        // With nothing waiting, a short budget holds nothing back.
        driver.core.forkWatch.budget.spend(50, at: .milliseconds(250))
        #expect(!takes(.milliseconds(300), waiting: false))
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 1)
        #expect(!takes(.milliseconds(300)))
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 2)
        // Turned off, the notices are let go: the time it was off is not counted as held back.
        driver.core.switchOff(at: .milliseconds(300))
        driver.core.switchOn(at: .seconds(10))
        #expect(takes(.seconds(10)))
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 2)
        #expect(driver.core.forkWatch.counts.noticesHeldBackFor == .milliseconds(150))
        // While rounds wait for a look, notices are left with the watch, not for want of budget.
        driver.core.forkWatch.budget.spend(60, at: .seconds(10))
        driver.failedLook(at: 10)
        #expect(!takes(.seconds(10) + .milliseconds(50)))
        #expect(driver.core.forkWatch.counts.noticesHeldBack == 2)
    }
}
