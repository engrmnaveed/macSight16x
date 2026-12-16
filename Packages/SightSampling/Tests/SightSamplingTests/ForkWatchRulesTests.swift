// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// Rules of the fork watch that a review broke one at a time with no test failing: each has its own test here.
struct ForkWatchRulesTests {
    static let shell = Fixture.key(10)
    static let other = Fixture.key(20, started: 2)

    @Test func `another account's descendant is not watched, though the person's below it are`() {
        let foreign = Fixture.key(11, started: 2)
        let below = Fixture.key(12, started: 3)
        var watch = ForkWatchState()
        let running = ForkWatchStateTests.running([
            Fixture.facts(Self.shell),
            Fixture.facts(foreign, parent: Self.shell, owner: Fixture.other),
            Fixture.facts(below, parent: foreign),
        ])
        _ = watch.refocus([Self.shell], running: running, personUserID: Fixture.person)
        #expect(Set(watch.waitingToBeWatched.keys) == [Self.shell, below])
        #expect(watch.counts.overWatchLimit == 0)
    }

    @Test func `an exec noticed reads the process again, without listing its children`() {
        var watch = ForkWatchStateTests.watching([Self.shell])
        watch.note(ForkNotices(notices: [.execed(Self.shell)], dropped: 0))
        let plan = ForkWatchStateTests.plan(&watch, at: .seconds(1))
        #expect(plan?.rereads == [Self.shell])
        #expect(plan?.parents.isEmpty == true)
    }

    @Test func `the room to watch under a focus process shrinks with each child the round watches`() {
        let children = [Fixture.key(11, started: 2), Fixture.key(12, started: 3)]
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell)]
                + children.map { Fixture.facts($0, parent: Self.shell) }))
        let watch = ScriptedForkWatch(alive: Set(children))
        let plan = WatchRoundReadingTests.plan(watchRoom: 1)
        let read = WatchRoundReading.read(plan, processes: processes, sockets: LimitedSockets([:]), watch: watch)
        #expect(read.children.count == 2)
        #expect(read.watched == [children[0]])
        #expect(read.watchesOverLimit == 1)
    }

    @Test func `a look that drops a focus process lets go of the children polled and the notices waiting for it`() {
        var watch = ForkWatchState()
        let running = ForkWatchStateTests.running([Fixture.facts(Self.shell), Fixture.facts(Self.other)])
        _ = watch.refocus([Self.shell, Self.other], running: running, personUserID: Fixture.person)
        guard let start = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else { return }
        _ = watch.complete(start, read: WatchRoundRead(watched: [Self.shell, Self.other]), isOn: true)
        let child = Fixture.key(21, started: 3)
        watch.note(ForkNotices(notices: [.forked(Self.other)], dropped: 0))
        guard let fork = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .milliseconds(10)) else { return }
        _ = watch.complete(fork, read: WatchRoundRead(
            children: [ProcessReading(pid: 21, facts: .success(Fixture.facts(child, parent: Self.other)))],
            childRoots: [child: Self.other]
        ), isOn: true)
        #expect(watch.polled[child] != nil)
        watch.note(ForkNotices(notices: [.forked(Self.other), .execed(Self.shell)], dropped: 0))
        let stops = watch.refocus([Self.shell], running: running, personUserID: Fixture.person)
        #expect(stops == [Self.other])
        #expect(watch.polled.isEmpty)
        let next = ForkWatchStateTests.plan(&watch, at: .seconds(2))
        #expect(next?.parents.isEmpty == true)
        #expect(next?.rereads == [Self.shell])
    }

    @Test func `a child that waited over the limit and is found gone takes its waiting connection with it`() {
        var run = Run(limit: 1)
        run.look(0, Fixture.findings([Fixture.facts(Self.shell)], sockets: [Self.shell: .complete([
            Fixture.connected(1),
        ])]))
        let child = Fixture.facts(Fixture.key(11, started: 2), parent: Self.shell)
        run.round(0.1, RoundFindings(
            children: [ProcessReading(pid: 11, facts: .success(child))],
            sockets: [child.key: .complete([Fixture.connected(2, local: 50001)])]
        ))
        #expect(run.state.processesWaiting.map(\.key) == [child.key])
        #expect(run.state.connectionsWaiting.count == 1)
        run.round(0.2, RoundFindings(exits: [child.key]))
        #expect(run.state.processesWaiting.isEmpty)
        #expect(run.state.connectionsWaiting.isEmpty)
        #expect(run.violations.isEmpty, "\(run.violations)")
    }

    @Test func `a child read without the focus process it descends from is not polled`() {
        var watch = ForkWatchStateTests.watching([Self.shell])
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let plan = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else { return }
        let child = Fixture.key(11, started: 2)
        _ = watch.complete(plan, read: WatchRoundRead(
            children: [ProcessReading(pid: 11, facts: .success(Fixture.facts(child, parent: Self.shell)))]
        ), isOn: true)
        #expect(watch.polled.isEmpty)
    }

    @Test func `another account's child is read once and not polled`() {
        var watch = ForkWatchStateTests.watching([Self.shell])
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let plan = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else { return }
        let child = Fixture.key(11, started: 2)
        let facts = Fixture.facts(child, parent: Self.shell, owner: Fixture.other)
        _ = watch.complete(plan, read: WatchRoundRead(
            children: [ProcessReading(pid: 11, facts: .success(facts))],
            childRoots: [child: Self.shell]
        ), isOn: true)
        #expect(watch.counts.childrenRead == 1)
        #expect(watch.polled.isEmpty)
    }

    @Test func `the children of a round that did not complete are not polled as if they had been reported`() {
        let watch = ScriptedForkWatch(alive: [Self.shell])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        driver.core.noteForkNotices(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard var plan = driver.core.beginWatchRound(at: .milliseconds(30)) else {
            Issue.record("The fork was not served")
            return
        }
        // A round whose moment is not after the latest is not a round: nothing of it is sent.
        plan.elapsed = .milliseconds(10)
        let child = Fixture.key(11, started: 2)
        let completion = driver.core.completeWatchRound(plan, read: WatchRoundRead(
            children: [ProcessReading(pid: 11, facts: .success(Fixture.facts(child, parent: Self.shell)))],
            childRoots: [child: Self.shell]
        ), signatures: [:], endedAt: .milliseconds(11), heldLook: false)
        #expect(!completion.outcome.isCompleted)
        #expect(driver.core.forkWatch.polled.isEmpty)
    }
}

/// The two rules that keep the exits a subscriber has still to be given in the table, each on its own: a look holds
/// them, and a round keeps whatever the look held while it adds to it.
struct ForkWatchHoldTests {
    static let shell = Fixture.key(10)
    static let gone = Fixture.key(30, started: 4)

    /// A driver whose table keeps an exit no time at all, with a subscriber that took the opening and the exit of
    /// `gone` from a look, and stopped.
    static func lagging() -> (CoreDriver, ScriptedForkWatch) {
        let watch = ScriptedForkWatch(alive: [shell])
        var driver = CoreDriver(table: ProcessTableState(keptAfterExit: .zero))
        driver.core.setProcessAttention(Attention(isWatched: true, focus: [shell]), at: .zero)
        _ = ProcessSubscriber(1, in: &driver)
        driver.look(at: 0, [Fixture.facts(shell), Fixture.facts(gone)])
        driver.look(at: 1, [Fixture.facts(shell)])
        return (driver, watch)
    }

    @Test func `a look keeps in the table the exits a subscriber has still to be given`() {
        var (driver, _) = Self.lagging()
        #expect(driver.core.state.table.process(Self.gone)?.exit != nil)
        driver.look(at: 2, [Fixture.facts(Self.shell)])
        #expect(driver.core.state.table.process(Self.gone)?.exit != nil)
    }

    @Test func `a round with process events keeps what the last look held in the table, and only adds to it`() {
        var (driver, watch) = Self.lagging()
        let child = Fixture.key(11, started: 2)
        let world = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(Self.shell),
            Fixture.facts(child, parent: Self.shell),
        ]))
        driver.round(at: 1.01, processes: world, watch: watch)
        driver.round(at: 1.02, processes: world, watch: watch, notices: [.forked(Self.shell)])
        #expect(driver.core.state.runningProcesses.contains { $0.key == child })
        #expect(driver.core.state.table.process(Self.gone)?.exit != nil)
    }
}
