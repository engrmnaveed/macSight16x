// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// When the fork watch says that it was at its limit (`LimitSpan`): each of the six signs, none where a look
/// alone was the reason, what makes two signs one span, and what the status says of it.
struct WatchLimitTests {
    static let shell = Fixture.key(10)
    static let child = Fixture.key(11, started: 2)
    static let sibling = Fixture.key(12, started: 3)

    /// Each round costs 10, and a poll 2 above a reserve of 150: one is read once 162 are held.
    static let tight = WatchBudget(perSecond: 1000, burst: 200, reserve: 150, perRound: 10)

    static func milliseconds(_ count: Int64) -> Duration {
        .seconds(1) + .milliseconds(count)
    }

    /// A watch of the shell that found these children in a round at one second, which read so much and more.
    static func found(
        _ children: [ProcessKey],
        reading calls: Int,
        budget: WatchBudget,
        _ change: (inout WatchRoundRead) -> Void = { _ in }
    ) throws -> ForkWatchState {
        var watch = WatchBudgetTests.watching(budget)
        watch.note(ForkNotices(notices: [.forked(shell)], dropped: 0))
        let plan = try #require(ForkWatchStateTests.plan(&watch, at: .seconds(1)))
        var read = ForkWatchStateTests.found(children)
        read.calls = calls
        change(&read)
        _ = watch.complete(plan, read: read, isOn: true)
        return watch
    }

    // MARK: - The six signs

    @Test func `a poll the budget holds past its slot is a sign, from the slot until the budget holds it`() throws {
        // 150 are left at one second, so the poll of 10 ms waits until 12 ms, and is read at the slot after: read late,
        // and never put off.
        var watch = try Self.found([Self.child], reading: 40, budget: Self.tight)
        #expect(watch.limited == nil)
        #expect(watch.nextDue() == Self.milliseconds(20))
        let plan = try #require(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(20)))
        _ = watch.complete(plan, read: ForkWatchStateTests.reread(Self.child), isOn: true)
        #expect(watch.counts.pollsPutOff == 0 && watch.counts.pollsLate == 1)
        #expect(watch.limited == LimitSpan(from: Self.milliseconds(10), to: Self.milliseconds(12)))
    }

    @Test func `a poll put off for want of budget is a sign`() throws {
        // 152 are left at one second, and 162 at 10 ms: nothing is held back, and one of the two polls is paid for.
        var watch = try Self.found([Self.child, Self.sibling], reading: 38, budget: Self.tight)
        let plan = try #require(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(10)))
        #expect(plan.rereads == [Self.sibling])
        #expect(watch.counts.pollsPutOff == 1)
        #expect(watch.limited == LimitSpan(at: Self.milliseconds(10)))
    }

    @Test func `a child left for want of room is a sign, and so is one that cannot be watched`() throws {
        let left = try Self.found([], reading: 0, budget: .proposed) { $0.leftToPass = [13] }
        #expect(left.counts.childrenLeftToPass == 1)
        #expect(left.limited == LimitSpan(at: .seconds(1)))
        let unwatched = try Self.found([Self.child], reading: 0, budget: .proposed) { $0.watchesOverLimit = 1 }
        #expect(unwatched.counts.watchesLeftToPass == 1)
        #expect(unwatched.limited == LimitSpan(at: .seconds(1)))
        let whole = try Self.found([Self.child], reading: 0, budget: .proposed)
        #expect(whole.limited == nil)
    }

    /// A core whose budget is spent at a moment, and holds the 18 that a fork's round costs ten seconds after it.
    static func spent(at time: Duration) -> CoreDriver {
        var driver = CoreDriver(forkWatch: ForkWatchState(budget: .proposed))
        driver.core.forkWatch.budget.spend(9000 + 8000 - 18, at: time)
        return driver
    }

    @Test func `notices the budget holds back are a sign, from when they were left until it holds a round for them`() {
        var driver = Self.spent(at: .zero)
        let early = driver.core.takesNotices(at: .seconds(2), waiting: true)
        #expect(!early)
        #expect(driver.core.forkWatch.limited == LimitSpan(at: .seconds(2)))
        let late = driver.core.takesNotices(at: .seconds(10), waiting: true)
        #expect(late)
        #expect(driver.core.forkWatch.limited == LimitSpan(from: .seconds(2), to: .seconds(10)))
        // With nothing waiting, a spent budget holds nothing back.
        var idle = Self.spent(at: .zero)
        let taken = idle.core.takesNotices(at: .seconds(2), waiting: false)
        #expect(!taken && idle.core.forkWatch.limited == nil)
    }

    @Test func `notices that a failed look goes on holding say nothing of the time after the budget held enough`() {
        var driver = Self.spent(at: .zero)
        _ = driver.core.takesNotices(at: .seconds(2), waiting: true)
        // The look fails, and rounds wait for one that completes: long after the ten seconds.
        driver.failedLook(at: 5)
        driver.look(at: 300, [Fixture.facts(Self.shell)])
        let taken = driver.core.takesNotices(at: .seconds(301), waiting: true)
        #expect(taken)
        #expect(driver.core.forkWatch.limited == LimitSpan(from: .seconds(2), to: .seconds(10)))
    }

    @Test func `turned off while the budget holds notices back, the span ends there`() {
        var driver = Self.spent(at: .zero)
        _ = driver.core.takesNotices(at: .seconds(2), waiting: true)
        driver.core.switchOff(at: .seconds(4))
        #expect(driver.core.forkWatch.limited == LimitSpan(from: .seconds(2), to: .seconds(4)))
    }

    /// The work that waits in the watch for a round.
    enum Work: CaseIterable {
        case forks, execs, starts

        var cost: Int {
            switch self {
            case .forks: ForkWatchState.Cost.forkedParent
            case .execs: ForkWatchState.Cost.exec
            case .starts: ForkWatchState.Cost.start
            }
        }

        /// A watch with three such pieces waiting, whose budget holds a round and so many of them.
        func waiting(holding pieces: Int) -> ForkWatchState {
            var watch = ForkWatchState(
                budget: WatchBudget(perSecond: 1000, burst: 10 + pieces * cost, reserve: 0, perRound: 10)
            )
            let keys = [shell, child, sibling]
            switch self {
            case .forks: watch.forked = Set(keys)
            case .execs: watch.execed = Set(keys)
            case .starts: watch.starting = Dictionary(uniqueKeysWithValues: keys.map { ($0, shell) })
            }
            return watch
        }
    }

    /// No notice waits with the system then, and no poll is late: what a waiting fork started can be over unseen.
    @Test(arguments: Work.allCases)
    func `work that the budget leaves out of a round is a sign, at each round that leaves some`(work: Work) throws {
        var watch = work.waiting(holding: 2)
        let first = try #require(ForkWatchStateTests.plan(&watch, at: .seconds(1)))
        #expect(watch.limited == LimitSpan(at: .seconds(1)))
        _ = watch.complete(first, read: WatchRoundRead(calls: 2 * work.cost), isOn: true)
        // The next round has the last of it, and leaves nothing.
        _ = try #require(ForkWatchStateTests.plan(&watch, at: .seconds(2)))
        #expect(watch.limited == LimitSpan(at: .seconds(1)))
        var whole = work.waiting(holding: 3)
        _ = try #require(ForkWatchStateTests.plan(&whole, at: .seconds(1)))
        #expect(whole.limited == nil)
    }

    /// The execs of children being polled ask for a round of their own, so they can be left waiting as any other work.
    @Test func `the exec of a polled child that the budget leaves out of a round is a sign, and is read next`() throws {
        // 12 are left at one second, and 13 at 1 ms: a round, and the exec of one of the two.
        var watch = try Self.found([Self.child, Self.sibling], reading: 178, budget: Self.tight) {
            $0.watched = [Self.child, Self.sibling]
        }
        watch.note(ForkNotices(notices: [.execed(Self.child), .execed(Self.sibling)], dropped: 0))
        #expect(watch.nextDue() == .seconds(1))
        let first = try #require(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(1)))
        #expect(first.rereads == [Self.child])
        #expect(watch.limited == LimitSpan(at: Self.milliseconds(1)))
        var read = ForkWatchStateTests.reread(Self.child)
        read.calls = ForkWatchState.Cost.exec
        _ = watch.complete(first, read: read, isOn: true)
        // One is left: the other is read once 12 are held again, before any poll.
        #expect(watch.nextDue() == Self.milliseconds(12))
        #expect(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(11)) == nil)
        #expect(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(12))?.rereads == [Self.sibling])
    }

    @Test func `the notice of a polled child's exec that the budget does not hold waits with the watch, a sign`() {
        let watch = ScriptedForkWatch(alive: [Self.shell, Self.child])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        let world = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(Self.shell),
            Fixture.facts(Self.child, parent: Self.shell),
        ]))
        driver.round(at: 0.3, processes: world, watch: watch, notices: [.forked(Self.shell)])
        #expect(driver.core.forkWatch.polled[Self.child] != nil)
        #expect(driver.core.forkWatch.limited == nil)
        // Spent, but for the 18 that a fork's round costs, which it holds again ten seconds on.
        let spent = driver.core.forkWatch.budget.available(at: CoreDriver.elapsed(0.3)) + 8000 - 18
        driver.core.forkWatch.budget.spend(spent, at: CoreDriver.elapsed(0.3))
        let early = driver.core.takesNotices(at: CoreDriver.elapsed(0.301), waiting: true)
        #expect(!early)
        #expect(driver.core.forkWatch.limited == LimitSpan(at: CoreDriver.elapsed(0.301)))
        #expect(driver.core.nextWatchDue(noticesWaiting: true) == CoreDriver.elapsed(10.3))
        let late = driver.core.takesNotices(at: CoreDriver.elapsed(10.3), waiting: true)
        #expect(late)
        let changed = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(Self.shell),
            Fixture.facts(Self.child, parent: Self.shell, program: "example-other"),
        ]))
        let round = driver.round(at: 10.3, processes: changed, watch: watch, notices: [.execed(Self.child)])
        #expect(round?.outcome.processEvents.map(\.summary) == ["changed 11"])
        let span = LimitSpan(from: CoreDriver.elapsed(0.301), to: CoreDriver.elapsed(10.3))
        #expect(driver.core.forkWatch.limited == span)
    }

    /// A core that watches at most two processes for the shell, after a look at which it had so many children.
    static func looked(children: Int) -> CoreDriver {
        var driver = CoreDriver(forkWatch: ForkWatchState(watchLimit: 2))
        driver.core.setProcessAttention(Attention(isWatched: false, focus: [shell]), at: .zero)
        driver.look(at: 5, family(children))
        return driver
    }

    static func family(_ children: Int) -> [ProcessFacts] {
        [Fixture.facts(shell)] + (0 ..< children).map {
            Fixture.facts(Fixture.key(Int32(20 + $0), started: 5), parent: shell)
        }
    }

    @Test func `a look with more descendants than are watched is a sign, and each after it goes on with the span`() {
        #expect(Self.looked(children: 1).core.forkWatch.limited == nil)
        var driver = Self.looked(children: 2)
        #expect(driver.core.forkWatch.limited == LimitSpan(at: .seconds(5)))
        for seconds in [10.0, 15, 20] {
            driver.look(at: seconds, Self.family(3))
        }
        driver.look(at: 25, Self.family(1))
        #expect(driver.core.forkWatch.limited == LimitSpan(from: .seconds(5), to: .seconds(20)))
    }

    // MARK: - No sign

    @Test func `a poll that only a look made late is no sign`() throws {
        var watch = try Self.found([Self.child], reading: 40, budget: .proposed)
        // A look held the rounds for half a second: the slot passed, with budget enough all the while.
        let plan = try #require(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(500)))
        _ = watch.complete(plan, read: ForkWatchStateTests.reread(Self.child), isOn: true)
        #expect(watch.counts.pollsLate == 1)
        #expect(watch.limited == nil)
    }

    @Test func `a poll that the budget held and then a look says only how long the budget did`() throws {
        var watch = try Self.found([Self.child], reading: 40, budget: Self.tight)
        _ = try #require(ForkWatchStateTests.plan(&watch, at: Self.milliseconds(500)))
        #expect(watch.limited == LimitSpan(from: Self.milliseconds(10), to: Self.milliseconds(12)))
    }

    // MARK: - One span or two

    @Test func `two signs less than a minute apart are one span, and a minute apart are two`() {
        var watch = ForkWatchState()
        watch.noteLimit(from: .seconds(10), to: .seconds(12))
        watch.noteLimit(from: .milliseconds(71999), to: .milliseconds(71999))
        #expect(watch.limited == LimitSpan(from: .seconds(10), to: .milliseconds(71999)))
        watch.noteLimit(from: .milliseconds(131_999), to: .seconds(132))
        #expect(watch.limited == LimitSpan(from: .milliseconds(131_999), to: .seconds(132)))
    }

    /// The store finds the span by its start, so one that has begun keeps it, and it never gets shorter.
    @Test func `a sign from before the span began, or inside it, changes nothing`() {
        var watch = ForkWatchState()
        watch.noteLimit(from: .seconds(100), to: .seconds(110))
        watch.noteLimit(from: .seconds(20), to: .seconds(25))
        watch.noteLimit(from: .seconds(99), to: .seconds(104))
        #expect(watch.limited == LimitSpan(from: .seconds(100), to: .seconds(110)))
    }

    // MARK: - The status

    static func status(_ driver: CoreDriver, at seconds: Double, isOn: Bool = true) -> SamplingStatus {
        driver.core.status(at: CoreDriver.elapsed(seconds), isOn: isOn, looksCompleted: 1)
    }

    @Test func `the status gives the span in the stream's time, and reads behind a cap for a minute after it`() {
        var driver = CoreDriver()
        driver.look(at: 0, [Fixture.facts(Self.shell)])
        #expect(Self.status(driver, at: 1).watchLimited == nil)
        #expect(Self.status(driver, at: 1).reading == .quiet)
        driver.core.forkWatch.noteLimit(from: .seconds(1), to: .seconds(3))
        let now = Self.status(driver, at: 3)
        #expect(now.watchLimited == ObservationGap(from: Fixture.at(1), to: Fixture.at(3), reason: .watchLimited))
        #expect(now.reading == .behindCap)
        #expect(!now.latestLookHitCap, "no look stopped at a cap")
        for seconds in stride(from: 5.0, through: 60, by: 5) {
            driver.look(at: seconds, [Fixture.facts(Self.shell)])
        }
        #expect(Self.status(driver, at: 62.999).reading == .behindCap)
        // The span is still given, for whoever stores it, once the reading is over.
        let after = Self.status(driver, at: 63)
        #expect(after.reading == .quiet)
        #expect(after.watchLimited == now.watchLimited)
    }

    @Test func `what is worse than a watch at its limit is read first, and starting after it`() {
        var driver = CoreDriver()
        driver.core.noteTurnedOn(at: .zero)
        driver.look(at: 0, [Fixture.facts(Self.shell)])
        driver.core.forkWatch.noteLimit(from: .seconds(1), to: .seconds(1))
        let limited = Self.status(driver, at: 1)
        func reading(_ change: (inout SamplingStatus) -> Void) -> SamplingStatus.Reading {
            var status = limited
            change(&status)
            return status.reading
        }
        #expect(reading { $0.turnedOnSince = Fixture.at(0) } == .behindCap)
        #expect(reading { $0.latestLookFailed = true } == .notObserving)
        #expect(reading { $0.lookUnderWayIsLate = true } == .behind)
        #expect(reading { $0.overdueSince = Fixture.at(1) } == .behind)
        #expect(reading { $0.overdueSince = Fixture.at(1); $0.lookUnderWaySince = Fixture.at(0) } == .stuck)
        #expect(Self.status(driver, at: 1, isOn: false).reading == .off)
    }
}
