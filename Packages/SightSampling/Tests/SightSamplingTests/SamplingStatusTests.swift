// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The provider's status as pure rules on the core: since when a look or a round is under way, from when the provider
/// is overdue (the scheduler's `overdueAfter()`, tested in `LookSchedulerTests+Overdue.swift`), and the counts beside
/// the unreadable processes (architecture §16.9).
struct SamplingStatusTests {
    /// What a look read: these processes, every one listed read whole, their sockets as given.
    static func read(
        _ processes: [ProcessReading],
        sockets: [ProcessKey: SocketsReading],
        socketsRead: Int = 0,
        unclassified: Int = 0
    ) -> LookRead {
        LookRead(
            processes: .success(ProcessScan(
                list: ProcessList(processes: processes, isComplete: true),
                baseline: ProcessBaseline(),
                readWhole: processes.count,
                unchanged: 0
            )),
            sockets: sockets,
            socketsRead: socketsRead,
            socketsUnclassified: unclassified
        )
    }

    @Test func `before the first look nothing is under way or overdue, and no count is reported`() {
        let driver = CoreDriver()
        let status = driver.core.status(at: .milliseconds(500), isOn: true, looksCompleted: 0)
        #expect(status.moment == Fixture.at(0.5))
        #expect(status.isOn)
        #expect(status.interval == .seconds(5))
        #expect(status.lookUnderWaySince == nil && status.roundUnderWaySince == nil)
        #expect(!status.isOverdue)
        #expect(status.latestCompletedLook == nil && !status.latestLookFailed)
        #expect(status.unreadableProcesses == .unknown(.notReported))
        #expect(status.unidentifiedProcesses == .unknown(.notReported))
        #expect(status.socketsPassedOver == .unknown(.notReported))
        #expect(status.exitsDropped == 0)
        #expect(status.forkWatch == ForkWatchCounts())
        #expect(status.noticesHeldBackSince == nil)
    }

    @Test func `a look whose reads take long says since when it is under way, then overdue until the next look`() {
        var driver = CoreDriver()
        let tool = Fixture.facts(Fixture.key(40, started: 3))
        driver.look(at: 0, [tool])
        guard let plan = driver.core.beginLook(at: .seconds(5)) else {
            Issue.record("The look at 5 s was refused")
            return
        }
        // Its reads are under way: the stream says nothing, and the status says since when.
        let reading = driver.core.status(at: .seconds(6), isOn: true, looksCompleted: 1)
        #expect(reading.lookUnderWaySince == Fixture.at(5))
        #expect(!reading.isOverdue)
        #expect(!driver.core.status(at: .milliseconds(11250), isOn: true, looksCompleted: 1).isOverdue)
        let stuck = driver.core.status(at: .milliseconds(11300), isOn: true, looksCompleted: 1)
        #expect(stuck.overdueSince == Fixture.at(11.25))
        #expect(stuck.lookUnderWaySince == Fixture.at(5))
        #expect(stuck.latestCompletedLook == Fixture.at(0))
        // Turned off, it is not overdue, though the look under way still is.
        let off = driver.core.status(at: .milliseconds(11300), isOn: false, looksCompleted: 1)
        #expect(!off.isOverdue && off.lookUnderWaySince == Fixture.at(5))
        // The reads return at 12 s: the look completes, stamped with its begin; the next look is still owed.
        _ = driver.core.completeLook(plan, read: Self.read(
            [ProcessReading(pid: 40, facts: .success(tool))],
            sockets: [tool.key: .complete([])]
        ), signatures: [:])
        driver.core.endLook(at: .seconds(12))
        let returned = driver.core.status(at: .seconds(12), isOn: true, looksCompleted: 2)
        #expect(returned.lookUnderWaySince == nil)
        #expect(returned.latestCompletedLook == Fixture.at(5))
        #expect(returned.overdueSince == Fixture.at(11.25))
        // The next look is on the grid after it, and sends the gap over the span: then nothing is owed.
        #expect(driver.core.nextDue() == .seconds(15))
        var subscriber = ProcessSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        driver.look(at: 15, [tool])
        let gap = subscriber.take(from: &driver).first
        #expect(gap == ObservationGap(from: Fixture.at(5), to: Fixture.at(15), reason: .fellBehind).map { .gap($0) })
        let after = driver.core.status(at: .milliseconds(15010), isOn: true, looksCompleted: 3)
        #expect(!after.isOverdue && after.lookUnderWaySince == nil)
        #expect(after.latestCompletedLook == Fixture.at(15))
    }

    @Test func `a look that fails says so, and the provider is not overdue while the next look is on time`() {
        var driver = CoreDriver()
        driver.look(at: 0, [Fixture.facts(Fixture.key(40))])
        driver.failedLook(at: 5)
        let failed = driver.core.status(at: .seconds(6), isOn: true, looksCompleted: 1)
        #expect(failed.latestLookFailed)
        #expect(failed.latestCompletedLook == Fixture.at(0))
        #expect(failed.lookUnderWaySince == nil && !failed.isOverdue)
        driver.look(at: 10, [Fixture.facts(Fixture.key(40))])
        let again = driver.core.status(at: .seconds(10), isOn: true, looksCompleted: 2)
        #expect(!again.latestLookFailed)
        #expect(again.latestCompletedLook == Fixture.at(10))
    }

    @Test func `the counts beside the unreadable processes: sockets passed over, keys unread, exits dropped`() {
        // A table that keeps one exit, so a second exit at the same look is dropped at its limit.
        var driver = CoreDriver(table: ProcessTableState(exitedLimit: 1))
        let shell = Fixture.facts(Fixture.key(10))
        let tools = [Fixture.facts(Fixture.key(41, started: 3)), Fixture.facts(Fixture.key(42, started: 4))]
        driver.look(at: 0, [shell] + tools)
        guard let plan = driver.core.beginLook(at: .seconds(5)) else {
            Issue.record("The look at 5 s was refused")
            return
        }
        let refused = Fixture.facts(Fixture.key(43, started: 5))
        let processes = [
            ProcessReading(pid: 10, facts: .success(shell)),
            ProcessReading(pid: 43, facts: .success(refused)),
            ProcessReading(pid: 44, facts: .failure(.refused)),
        ]
        _ = driver.core.completeLook(plan, read: Self.read(
            processes,
            sockets: [shell.key: .complete([]), refused.key: .failed(.refused)],
            socketsRead: 5,
            unclassified: 2
        ), signatures: [:])
        driver.core.endLook(at: .milliseconds(5010))
        let status = driver.core.status(at: .milliseconds(5010), isOn: true, looksCompleted: 2)
        #expect(status.unreadableProcesses == .known(1))
        #expect(status.unidentifiedProcesses == .known(1))
        #expect(status.socketsPassedOver == .known(2))
        #expect(status.exitsDropped == 1)
        // The status and the capabilities say the same of the unreadable processes.
        #expect(status.unreadableProcesses == driver.core.connectionCapabilities.unreadableProcesses)
    }

    @Test func `the fork watch's counts, what it watches and polls, and since when a round is under way`() {
        let shell = SamplingCoreForkWatchTests.shell
        let child = SamplingCoreForkWatchTests.child
        let watch = ScriptedForkWatch(alive: [shell, child])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        #expect(driver.core.status(at: .milliseconds(100), isOn: true, looksCompleted: 1).processesWatched == 1)
        driver.core.noteForkNotices(ForkNotices(notices: [.forked(shell)], dropped: 0))
        guard let plan = driver.core.beginWatchRound(at: .milliseconds(300)) else {
            Issue.record("The fork asked for no round")
            return
        }
        let during = driver.core.status(at: .milliseconds(301), isOn: true, looksCompleted: 1)
        #expect(during.roundUnderWaySince == Fixture.at(0.3))
        #expect(during.lookUnderWaySince == nil)
        let world = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(shell),
            Fixture.facts(child, parent: shell),
        ]))
        let read = WatchRoundReading.read(plan, processes: world, sockets: LimitedSockets([:]), watch: watch)
        _ = driver.core.completeWatchRound(
            plan,
            read: read,
            signatures: [:],
            endedAt: .milliseconds(302),
            heldLook: false
        )
        let after = driver.core.status(at: .milliseconds(302), isOn: true, looksCompleted: 1)
        #expect(after.roundUnderWaySince == nil)
        #expect(after.processesWatched == 2)
        #expect(after.childrenPolled == 1)
        #expect(after.forkWatch == driver.core.forkWatch.counts)
        #expect(after.forkWatch.childrenRead == 1)
        #expect(after.forkWatch.rounds == 2)
    }

    @Test func `notices held back for want of budget show since when, until they are taken`() {
        // A budget spent, refilling ten reads a second: it holds a fork's round, 18 reads, only after 1.8 s.
        let budget = WatchBudget(perSecond: 10, burst: 100, reserve: 0, perRound: 13)
        var driver = CoreDriver(forkWatch: ForkWatchState(budget: budget))
        driver.core.forkWatch.budget.spend(100, at: .zero)
        let early = driver.core.takesNotices(at: .milliseconds(200), waiting: true)
        #expect(!early)
        let held = driver.core.status(at: .milliseconds(300), isOn: true, looksCompleted: 1)
        #expect(held.noticesHeldBackSince == Fixture.at(0.2))
        #expect(held.forkWatch.noticesHeldBack == 1)
        let later = driver.core.takesNotices(at: .seconds(4), waiting: true)
        #expect(later)
        let taken = driver.core.status(at: .seconds(4), isOn: true, looksCompleted: 1)
        #expect(taken.noticesHeldBackSince == nil)
        #expect(taken.forkWatch.noticesHeldBackFor == .milliseconds(3800))
    }
}
