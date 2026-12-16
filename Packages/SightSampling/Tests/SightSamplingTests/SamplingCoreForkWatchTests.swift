// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The core with the fork watch: rounds only between looks, notices that wait for a look to end, what is watched
/// following each look, and a round's events and exits held for subscribers as a look's are.
struct SamplingCoreForkWatchTests {
    static let shell = Fixture.key(10)
    static let child = Fixture.key(11, started: 2)
    static let focus = Attention(isWatched: false, focus: [shell])

    /// A driver whose first look saw the shell, made the focus, and whose first round started watching it.
    static func watchingShell(
        _ watch: ScriptedForkWatch,
        limit: Int = ProviderStream.openRecordLimit,
        table: ProcessTableState = ProcessTableState()
    ) -> CoreDriver {
        var driver = CoreDriver(limit: limit, table: table)
        driver.core.setProcessAttention(Self.focus, at: .zero)
        driver.look(at: 0, [Fixture.facts(Self.shell)])
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell)]))
        driver.round(at: 0.02, processes: processes, watch: watch)
        return driver
    }

    @Test func `a look watches the focus at the next round, and stops it at the look that drops it`() {
        let watch = ScriptedForkWatch(alive: [Self.shell])
        var driver = CoreDriver()
        driver.core.setProcessAttention(Self.focus, at: .zero)
        let first = driver.look(at: 0, [Fixture.facts(Self.shell)])
        #expect(first?.watchStops == [])
        #expect(driver.core.nextWatchDue() == .microseconds(1))
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell)]))
        #expect(driver.round(at: 0.02, processes: processes, watch: watch) != nil)
        #expect(watch.watched == [Self.shell])
        driver.core.setProcessAttention(.background, at: .milliseconds(100))
        let second = driver.look(at: 5, [Fixture.facts(Self.shell)])
        #expect(second?.watchStops == [Self.shell])
    }

    @Test func `with no fork watch a look asks to watch nothing, and no round is ever due`() {
        var driver = CoreDriver()
        driver.core = SamplingCore(
            configuration: Fixture.configuration(),
            time: StreamTime(base: Fixture.start, origin: .zero),
            watchesForks: false
        )
        driver.core.setProcessAttention(Self.focus, at: .zero)
        driver.look(at: 0, [Fixture.facts(Self.shell)])
        #expect(driver.core.forkWatch.waitingToBeWatched.isEmpty)
        #expect(driver.core.nextWatchDue() == nil)
        #expect(driver.core.beginWatchRound(at: .milliseconds(20)) == nil)
        #expect(driver.core.forkWatch.counts == ForkWatchCounts())
    }

    @Test func `a round begins only after the time the latest look or round began, and its due time says so`() {
        let watch = ScriptedForkWatch(alive: [Self.shell])
        var driver = CoreDriver()
        driver.core.setProcessAttention(Self.focus, at: .zero)
        driver.look(at: 2, [Fixture.facts(Self.shell)])
        #expect(driver.core.nextWatchDue() == .seconds(2) + .microseconds(1))
        #expect(driver.core.beginWatchRound(at: .seconds(2)) == nil)
        #expect(driver.core.beginWatchRound(at: .seconds(1)) == nil)
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell)]))
        #expect(driver.round(at: 2.001, processes: processes, watch: watch) != nil)
        driver.core.noteForkNotices(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        #expect(driver.core.nextWatchDue() == .milliseconds(2001) + .microseconds(1))
        #expect(driver.core.beginWatchRound(at: .milliseconds(2001)) == nil)
        // The margin is a microsecond, above the resolution of the stream's dates: two moments never read as one.
        #expect(driver.core.beginWatchRound(at: .milliseconds(2001) + .nanoseconds(999)) == nil)
        #expect(driver.core.beginWatchRound(at: .milliseconds(2001) + .microseconds(1)) != nil)
    }

    @Test func `no round begins during a look, nor a look during a round; notices wait for the look to end`() {
        let watch = ScriptedForkWatch(alive: [Self.shell])
        var driver = Self.watchingShell(watch)
        guard let look = driver.core.beginLook(at: .seconds(5)) else {
            Issue.record("The look at its slot was refused")
            return
        }
        driver.core.noteForkNotices(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        #expect(driver.core.nextWatchDue() == .milliseconds(20) + .microseconds(1))
        #expect(driver.core.beginWatchRound(at: .seconds(5) + .milliseconds(1)) == nil)
        let found = Fixture.findings([Fixture.facts(Self.shell)])
        _ = driver.core.completeLook(look, read: LookRead(
            processes: found.processes.map { ProcessScan(
                list: $0,
                baseline: ProcessBaseline(),
                readWhole: 1,
                unchanged: 0
            ) },
            sockets: found.sockets,
            socketsRead: 0
        ), signatures: [:])
        #expect(driver.core.beginWatchRound(at: .seconds(5) + .milliseconds(2)) == nil)
        driver.core.endLook(at: .seconds(5) + .milliseconds(3))
        guard let round = driver.core.beginWatchRound(at: .seconds(5) + .milliseconds(4)) else {
            Issue.record("The notice taken during the look did not ask for a round once it ended")
            return
        }
        #expect(round.parents == [Self.shell])
        #expect(driver.core.isWatchRoundUnderWay)
        #expect(driver.core.beginLook(at: .seconds(10)) == nil)
        #expect(driver.core.beginWatchRound(at: .seconds(10)) == nil)
        _ = driver.core.completeWatchRound(
            round,
            read: WatchRoundRead(),
            signatures: [:],
            endedAt: .seconds(10),
            heldLook: true
        )
        #expect(!driver.core.isWatchRoundUnderWay)
        #expect(driver.core.beginLook(at: .seconds(10)) != nil)
    }

    @Test func `a subscriber gets a round's events, and one that falls behind after a round resyncs to its moment`() {
        let watch = ScriptedForkWatch(alive: [Self.shell, Self.child])
        var driver = Self.watchingShell(watch, limit: 4)
        var subscriber = ProcessSubscriber(1, in: &driver)
        var connections = ConnectionSubscriber(2, in: &driver)
        subscriber.take(from: &driver)
        connections.take(from: &driver)
        let world = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(Self.shell),
            Fixture.facts(Self.child, parent: Self.shell),
        ]))
        let sockets = LimitedSockets([Self.child: [Fixture.connected(1)]])
        driver.round(at: 0.3, processes: world, sockets: sockets, watch: watch, notices: [.forked(Self.shell)])
        #expect(subscriber.take(from: &driver).map(\.summary) == ["appeared 11"])
        #expect(connections.take(from: &driver).map(\.summary) == ["appeared 10"])
        // The subscriber stops; the child runs other programs at round after round until its buffer overflows.
        for step in 1 ... 8 {
            let changed = ScriptedProcesses(list: Fixture.list([
                Fixture.facts(Self.shell),
                Fixture.facts(Self.child, parent: Self.shell, program: "example-\(step)"),
            ]))
            driver.round(
                at: 0.3 + Double(step) / 100,
                processes: changed,
                sockets: sockets,
                watch: watch,
                notices: [.execed(Self.child)]
            )
        }
        #expect(driver.core.timesFellBehind(1) == 1)
        let told = subscriber.take(from: &driver)
        let gap = ObservationGap(from: Fixture.at(0.3), to: Fixture.at(0.38), reason: .subscriberFellBehind)
        #expect(told.first == gap.map { .gap($0) })
        #expect(told.last == .resynchronized)
        #expect(subscriber.audit.violations.isEmpty, "\(subscriber.audit.violations)")
        #expect(subscriber.audit.finish() == nil)
        #expect(connections.take(from: &driver).isEmpty)
        #expect(connections.audit.violations.isEmpty)
    }

    /// A review's schedule, with the exits coming from rounds: a chain 6, 7, 14 under the focus; the subscriber takes
    /// 7's exit and stops; 14 exits, then 6; it asks after the table would have let 7 go. With a table that keeps an
    /// exit no time at all, the round that reports 14's exit would let 7 go at once.
    @Test(arguments: [ProcessTableState(), ProcessTableState(keptAfterExit: .zero)])
    func `a round's exits are held for subscribers, so a resync stays in ancestor order`(table: ProcessTableState) {
        let top = Fixture.key(6)
        let middle = Fixture.key(7, started: 2)
        let bottom = Fixture.key(14, started: 3)
        let busy = Fixture.key(20, started: 4)
        let watch = ScriptedForkWatch(alive: [top, middle, bottom])
        var driver = CoreDriver(limit: 4, table: table)
        driver.core.setProcessAttention(Attention(isWatched: false, focus: [top]), at: .zero)
        let tree = [Fixture.facts(top), Fixture.facts(middle, parent: top), Fixture.facts(bottom, parent: middle)]
        driver.look(at: 0, tree + [Fixture.facts(busy)])
        var subscriber = ProcessSubscriber(1, in: &driver)
        driver.round(at: 0.01, processes: ScriptedProcesses(list: Fixture.list(tree)), watch: watch)
        #expect(watch.watched == [top, middle, bottom])
        subscriber.take(from: &driver)
        let none = ScriptedProcesses(list: Fixture.list([]))
        driver.round(at: 55, processes: none, watch: watch, notices: [.exited(middle)])
        subscriber.take(from: &driver)
        #expect(subscriber.held == [top, bottom, busy])
        // Looks in between move the stream's time and fill the buffer: the busy process runs a new program at each.
        for seconds in stride(from: 60, through: 135, by: 5) {
            if seconds == 70 {
                driver.round(at: 69, processes: none, watch: watch, notices: [.exited(bottom)])
            }
            if seconds == 120 {
                driver.round(at: 119, processes: none, watch: watch, notices: [.exited(top)])
            }
            var facts = [Fixture.facts(busy, program: "example-\(seconds)")]
            if seconds < 120 {
                facts.append(Fixture.facts(top))
            }
            if seconds < 70 {
                facts.append(Fixture.facts(bottom, parent: middle))
            }
            let look = driver.look(at: Double(seconds), facts)
            #expect(look?.outcome.processEvents.contains { $0.isExit } == false, "only rounds report the exits")
        }
        #expect(driver.core.timesFellBehind(1) == 1)
        let told = subscriber.take(from: &driver).map(\.summary)
        let parentExit = told.firstIndex(of: "exited 6")
        let childExit = told.firstIndex(of: "exited 14")
        #expect(parentExit != nil && childExit != nil, "\(told)")
        #expect((parentExit ?? .max) < (childExit ?? .min), "\(told)")
        #expect(subscriber.audit.violations.isEmpty, "\(subscriber.audit.violations)")
        #expect(subscriber.audit.finish() == nil)
    }
}
