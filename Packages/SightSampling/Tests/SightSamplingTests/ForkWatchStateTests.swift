// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// What the fork watch watches and polls: the focus processes and their descendants within a limit each, children
/// polled on their schedule within a limit, notices only for what is watched, and what is left to the pass counted.
struct ForkWatchStateTests {
    static let shell = Fixture.key(10)
    static let other = Fixture.key(20, started: 2)

    /// Running records for these facts, as the stream would report them.
    static func running(_ facts: [ProcessFacts]) -> [ProcessKey: ObservedProcess] {
        var state = SamplingState(configuration: Fixture.configuration())
        _ = state.look(at: Fixture.at(0), causes: [], found: Fixture.findings(facts))
        return state.running
    }

    /// A tree under the shell: `width` children, each with `width` children of its own.
    static func tree(width: Int) -> [ProcessFacts] {
        var facts = [Fixture.facts(shell), Fixture.facts(other)]
        var pid: Int32 = 100
        for _ in 0 ..< width {
            let child = Fixture.key(pid, started: Int64(pid))
            facts.append(Fixture.facts(child, parent: shell))
            pid += 1
            for _ in 0 ..< width {
                facts.append(Fixture.facts(Fixture.key(pid, started: Int64(pid)), parent: child))
                pid += 1
            }
        }
        return facts
    }

    static func plan(_ watch: inout ForkWatchState, at elapsed: Duration, known: Set<Int32> = []) -> WatchRoundPlan? {
        watch.plan(at: elapsed, knownPIDs: { known }, personUserID: Fixture.person, socketLimit: 100)
    }

    @Test func `a look watches the focus and its descendants, nearest first, within the limit, and counts the rest`() {
        var watch = ForkWatchState(pollLimit: 4, watchLimit: 4)
        let running = Self.running(Self.tree(width: 3))
        let stops = watch.refocus([Self.shell], running: running, personUserID: Fixture.person)
        #expect(stops.isEmpty)
        // The shell and its three children; their nine children are over the limit.
        #expect(watch.waitingToBeWatched.keys.map(\.pid).sorted() == [10, 100, 104, 108])
        #expect(Set(watch.waitingToBeWatched.values) == [Self.shell])
        #expect(watch.counts.overWatchLimit == 9)
        #expect(watch.nextDue() == .zero)
    }

    @Test func `a focus process the stream does not report, or of another account, is not watched`() {
        var watch = ForkWatchState()
        let foreign = Fixture.key(30, started: 3)
        let running = Self.running([Fixture.facts(Self.shell), Fixture.facts(foreign, owner: Fixture.other)])
        _ = watch.refocus([foreign, Fixture.key(99)], running: running, personUserID: Fixture.person)
        #expect(watch.waitingToBeWatched.isEmpty)
        #expect(watch.nextDue() == nil)
    }

    @Test func `a round starts what a look asked for; a later look that drops the focus stops it`() {
        var watch = ForkWatchState()
        let running = Self.running([Fixture.facts(Self.shell)])
        _ = watch.refocus([Self.shell], running: running, personUserID: Fixture.person)
        guard let plan = Self.plan(&watch, at: .seconds(1)) else {
            Issue.record("No round was due to start watching")
            return
        }
        #expect(plan.starts == [Self.shell])
        #expect(watch.nextDue() == nil)
        let stops = watch.complete(plan, read: WatchRoundRead(watched: [Self.shell]), isOn: true)
        #expect(stops.isEmpty)
        #expect(watch.watched == [Self.shell: Self.shell])
        #expect(watch.refocus([], running: running, personUserID: Fixture.person) == [Self.shell])
        #expect(watch.watched.isEmpty)
    }

    @Test func `a process not registered in time is counted, and asked for again after the next look`() {
        var watch = ForkWatchState()
        let running = Self.running([Fixture.facts(Self.shell)])
        _ = watch.refocus([Self.shell], running: running, personUserID: Fixture.person)
        guard let plan = Self.plan(&watch, at: .seconds(1)) else { return }
        _ = watch.complete(plan, read: WatchRoundRead(notWatched: [Self.shell: .notSupported]), isOn: true)
        #expect(watch.watched.isEmpty && watch.waitingToBeWatched.isEmpty)
        #expect(watch.counts.watchFailures == 1)
        _ = watch.refocus([Self.shell], running: running, personUserID: Fixture.person)
        #expect(watch.waitingToBeWatched == [Self.shell: Self.shell])
    }

    @Test func `a notice for a process not watched is dropped; one for a watched process asks for a round at once`() {
        var watch = Self.watching([Self.shell])
        watch.note(ForkNotices(notices: [.forked(Self.other), .execed(Self.other)], dropped: 2))
        #expect(watch.nextDue() == nil)
        #expect(watch.counts.noticesDropped == 2)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        #expect(watch.nextDue() == .zero)
        let plan = Self.plan(&watch, at: .seconds(3), known: [10, 20])
        #expect(plan?.parents == [Self.shell])
        // A fork reads the parent again too, so an exec it made comes no later than the children it started.
        #expect(plan?.rereads == [Self.shell])
        #expect(plan?.roots == [Self.shell: Self.shell])
        #expect(plan?.known == [10, 20])
        #expect(watch.nextDue() == nil)
    }

    @Test func `a child found is polled on its schedule, then left to the pass after a second`() {
        var watch = Self.watching([Self.shell])
        let child = Fixture.key(11, started: 2)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let first = Self.plan(&watch, at: .seconds(10)) else { return }
        _ = watch.complete(first, read: Self.found([child]), isOn: true)
        #expect(watch.polled[child]?.next == .seconds(10) + .milliseconds(10))
        #expect(watch.nextDue() == .seconds(10) + .milliseconds(10))
        #expect(Self.plan(&watch, at: .seconds(10) + .milliseconds(9)) == nil)
        var now = Duration.seconds(10)
        var polls = 0
        while let due = watch.nextDue() {
            now = max(now, due)
            guard let plan = Self.plan(&watch, at: now) else { break }
            #expect(plan.rereads == [child])
            _ = watch.complete(plan, read: Self.reread(child), isOn: true)
            polls += 1
        }
        #expect(polls == 55)
        #expect(now == .seconds(11))
        #expect(watch.polled.isEmpty)
        #expect(watch.counts.pollsEnded == 1)
        #expect(watch.counts.polls == 55)
    }

    @Test func `a polled child that reads gone, or another key on its pid, is let go and no longer watched`() {
        var watch = Self.watching([Self.shell])
        let child = Fixture.key(11, started: 2)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let first = Self.plan(&watch, at: .seconds(10)) else { return }
        _ = watch.complete(first, read: Self.found([child], watched: true), isOn: true)
        #expect(watch.watched[child] == Self.shell)
        guard let poll = Self.plan(&watch, at: .seconds(10) + .milliseconds(10)) else { return }
        let reused = ProcessReading(pid: 11, facts: .success(Fixture.facts(Fixture.key(11, started: 9))))
        let stops = watch.complete(poll, read: WatchRoundRead(rereads: [child: reused]), isOn: true)
        #expect(stops == [child])
        #expect(watch.polled[child] == nil && watch.watched[child] == nil)
    }

    @Test func `at most the poll limit are polled at once; the rest are counted and left to the pass`() {
        var watch = ForkWatchState(pollLimit: 2)
        watch = Self.watching([Self.shell], into: watch)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let plan = Self.plan(&watch, at: .seconds(1)) else { return }
        #expect(plan.childRoom == 2)
        let children = [Fixture.key(11, started: 2), Fixture.key(12, started: 3)]
        var read = Self.found(children)
        read.leftToPass = [13, 14, 15]
        _ = watch.complete(plan, read: read, isOn: true)
        #expect(watch.polled.count == 2)
        #expect(watch.counts.childrenLeftToPass == 3)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        let next = Self.plan(&watch, at: .seconds(1) + .milliseconds(1))
        #expect(next?.childRoom == 0)
        // A later listing does not take them, or count them, again until the next look has read them.
        #expect(next.map { Set([13, 14, 15]).isSubset(of: $0.known) } == true)
        _ = watch.refocus(
            [Self.shell],
            running: Self.running([Fixture.facts(Self.shell)]),
            personUserID: Fixture.person
        )
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        #expect(Self.plan(&watch, at: .seconds(2))?.known.contains(13) == false)
    }

    @Test func `an exit noticed lets the process go, and a round's watch room is what the limit leaves`() {
        var watch = ForkWatchState(watchLimit: 3)
        watch = Self.watching([Self.shell, Fixture.key(11, started: 2)], into: watch)
        watch.note(ForkNotices(notices: [.exited(Fixture.key(11, started: 2)), .forked(Self.shell)], dropped: 0))
        guard let plan = Self.plan(&watch, at: .seconds(2)) else { return }
        #expect(plan.exits == [Fixture.key(11, started: 2)])
        #expect(plan.watchRoom == [Self.shell: 1])
        let stops = watch.complete(plan, read: WatchRoundRead(), isOn: true)
        #expect(stops == [Fixture.key(11, started: 2)])
        #expect(watch.watched == [Self.shell: Self.shell])
    }

    @Test func `turned off, everything is stopped, and a round that ends after that stops what it started`() {
        var watch = Self.watching([Self.shell])
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let plan = Self.plan(&watch, at: .seconds(2)) else { return }
        let child = Fixture.key(11, started: 2)
        let stops = watch.complete(plan, read: Self.found([child], watched: true), isOn: false)
        #expect(stops == [Self.shell, child])
        #expect(watch.watched.isEmpty && watch.polled.isEmpty && watch.nextDue() == nil)
    }

    /// A watch that watches these processes, all for the first.
    static func watching(_ keys: [ProcessKey], into start: ForkWatchState = ForkWatchState()) -> ForkWatchState {
        var watch = start
        let facts = keys.enumerated().map { index, key in
            Fixture.facts(key, parent: index == 0 ? Fixture.launchd : keys[0])
        }
        _ = watch.refocus([keys[0]], running: Self.running(facts), personUserID: Fixture.person)
        if let plan = watch.plan(at: .zero, knownPIDs: { [] }, personUserID: Fixture.person, socketLimit: 1) {
            _ = watch.complete(plan, read: WatchRoundRead(watched: Set(keys)), isOn: true)
        }
        return watch
    }

    /// What a round that found these children of the shell read.
    static func found(_ children: [ProcessKey], watched: Bool = false) -> WatchRoundRead {
        WatchRoundRead(
            children: children.map { ProcessReading(pid: $0.pid, facts: .success(Fixture.facts($0, parent: shell))) },
            childRoots: Dictionary(uniqueKeysWithValues: children.map { ($0, shell) }),
            watched: watched ? Set(children) : []
        )
    }

    /// What a round that read a child again, unchanged, read.
    static func reread(_ child: ProcessKey) -> WatchRoundRead {
        WatchRoundRead(rereads: [child: ProcessReading(pid: child.pid, facts: .success(Fixture.facts(child)))])
    }
}
