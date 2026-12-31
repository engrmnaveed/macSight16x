// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Synchronization
import Testing

/// The fork watch's budget: it refills each second and allows a burst, and what it pays for comes in order, notices
/// first, then the first reads of new children, then polls above its reserve.
struct WatchBudgetTests {
    static let small = WatchBudget(perSecond: 100, burst: 300, reserve: 50, perRound: 10)

    @Test func `it starts full, refills in proportion to the time passed, and never holds more than its burst`() {
        var budget = Self.small
        #expect(budget.available(at: .zero) == 300)
        budget.spend(250, at: .seconds(1))
        #expect(budget.available(at: .seconds(1)) == 50)
        #expect(budget.available(at: .seconds(1) + .milliseconds(500)) == 100)
        #expect(budget.available(at: .seconds(10)) == 300)
    }

    @Test func `a round that read more than was left leaves a debt the time to come pays, no larger than a burst`() {
        var budget = Self.small
        budget.spend(400, at: .zero)
        #expect(budget.available(at: .zero) == -100)
        #expect(budget.ready(for: 10) == .milliseconds(1100))
        budget.spend(10000, at: .zero)
        #expect(budget.available(at: .zero) == -300)
        #expect(budget.ready(for: 0) == .seconds(3))
    }

    @Test func `it says when it will hold so much: at once when it does`() {
        var budget = Self.small
        #expect(budget.ready(for: 300) == .zero)
        budget.spend(300, at: .seconds(2))
        #expect(budget.ready(for: 1) == .seconds(2) + .milliseconds(10))
        #expect(budget.ready(for: 60) == .seconds(2) + .milliseconds(600))
        #expect(budget.available(at: .seconds(2) + .milliseconds(600)) == 60)
        #expect(budget.available(at: .seconds(2) + .milliseconds(599)) == 59)
    }

    @Test func `the proposed budget leaves a round, its reserve and room for children`() {
        let budget = WatchBudget.proposed
        #expect(budget.burst > budget.reserve + budget.perRound + ForkWatchState.Cost.child)
        #expect(budget.perSecond > 0 && budget.reserve > 0)
    }

    // MARK: - Spending it

    static let shell = Fixture.key(10)

    /// A watch that watches the shell, with this budget.
    static func watching(_ budget: WatchBudget) -> ForkWatchState {
        ForkWatchStateTests.watching([shell], into: ForkWatchState(budget: budget))
    }

    @Test func `a notice is served at once while the budget holds a round, and waits for it when it does not`() {
        var watch = Self.watching(WatchBudget(perSecond: 100, burst: 120, reserve: 10, perRound: 100))
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let first = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else {
            Issue.record("A fork with budget left was not served at once")
            return
        }
        _ = watch.complete(first, read: WatchRoundRead(calls: 20), isOn: true)
        // The round and its reads spent everything: the next fork waits until a round and a fork's reads are held.
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        let refilled = Duration.seconds(1) + .milliseconds(1000 + 10 * ForkWatchState.Cost.forkedParent)
        #expect(watch.nextDue() == refilled, "\(String(describing: watch.nextDue()))")
        #expect(ForkWatchStateTests.plan(&watch, at: .seconds(2)) == nil)
        #expect(watch.hasNotices)
        #expect(ForkWatchStateTests.plan(&watch, at: refilled)?.parents == [Self.shell])
    }

    @Test func `polls are read only above the reserve: below it a poll due moves to its next slot, never made up`() {
        var watch = Self.watching(WatchBudget(perSecond: 1000, burst: 200, reserve: 150, perRound: 10))
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let first = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else { return }
        let child = Fixture.key(11, started: 2)
        var found = ForkWatchStateTests.found([child])
        found.calls = 40
        _ = watch.complete(first, read: found, isOn: true)
        // 200 less a round and 40 reads leaves 150: a poll would go below the reserve.
        #expect(watch.polled[child]?.next == .seconds(1) + .milliseconds(10))
        #expect(watch.nextDue() == .seconds(1) + .milliseconds(20))
        // A fork at 12 ms is served from the reserve; the poll due is moved to its next slot.
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        let fork = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .milliseconds(12))
        #expect(fork?.rereads == [Self.shell])
        #expect(watch.polled[child]?.next == .seconds(1) + .milliseconds(20))
        #expect(watch.counts.pollsPutOff == 1)
    }

    @Test func `the exit of a child being polled waits for its next poll, not a round of its own`() {
        var watch = Self.watching(.unlimited)
        let child = Fixture.key(11, started: 2)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let fork = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else { return }
        _ = watch.complete(fork, read: ForkWatchStateTests.found([child], watched: true), isOn: true)
        // A new program that has ended again leaves nothing to read, so it asks for no round either.
        watch.note(ForkNotices(notices: [.execed(child), .exited(child)], dropped: 0))
        #expect(watch.nextDue() == .seconds(1) + .milliseconds(10))
        let poll = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .milliseconds(10))
        #expect(poll?.exits == [child])
        #expect(poll?.rereads.isEmpty == true)
        // The shell is watched and not polled: its exit asks for a round at once.
        watch.note(ForkNotices(notices: [.exited(Self.shell)], dropped: 0))
        #expect((watch.nextDue() ?? .seconds(9)) <= .seconds(1) + .milliseconds(10))
    }

    @Test func `the exec of a child being polled is read at once, and its polls keep their slots`() {
        var watch = Self.watching(.proposed)
        let child = Fixture.key(11, started: 2)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let fork = ForkWatchStateTests.plan(&watch, at: .seconds(1)) else { return }
        _ = watch.complete(fork, read: ForkWatchStateTests.found([child], watched: true), isOn: true)
        #expect(ForkWatchStateTests.plan(&watch, at: .seconds(1) + .milliseconds(3)) == nil)
        watch.note(ForkNotices(notices: [.execed(child)], dropped: 0))
        #expect((watch.nextDue() ?? .seconds(9)) <= .seconds(1) + .milliseconds(3))
        guard let exec = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .milliseconds(3)) else {
            Issue.record("The exec of a polled child was not read at once")
            return
        }
        #expect(exec.rereads == [child] && exec.parents.isEmpty)
        _ = watch.complete(exec, read: ForkWatchStateTests.reread(child), isOn: true)
        #expect(watch.polled[child]?.next == .seconds(1) + .milliseconds(10))
        #expect(watch.counts.polls == 0)
        #expect(watch.limited == nil)
    }

    @Test func `a listing costs more the more children it lists`() {
        let shell = Self.shell
        let children = (100 ..< 180).map { Fixture.key(Int32($0), started: Int64($0)) }
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell)]
                + children.map { Fixture.facts($0, parent: shell) }))
        let plan = WatchRoundPlan(
            elapsed: .seconds(1),
            parents: [shell],
            rereads: [],
            exits: [],
            starts: [],
            roots: [shell: shell],
            known: Set([10] + children.map(\.pid)),
            childRoom: 32,
            watchRoom: [shell: 256],
            personUserID: Fixture.person,
            socketLimit: 100
        )
        let read = WatchRoundReading.read(
            plan,
            processes: processes,
            sockets: LimitedSockets([:]),
            watch: ScriptedForkWatch()
        )
        #expect(read.calls == ForkWatchState.Cost.listing + 80 / ForkWatchState.Cost.listedPerRead)
    }

    @Test func `children found apart are polled on the one grid, so their polls share rounds`() {
        var watch = Self.watching(.unlimited)
        let first = Fixture.key(11, started: 2)
        let second = Fixture.key(12, started: 3)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let one = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .microseconds(300)) else { return }
        _ = watch.complete(one, read: ForkWatchStateTests.found([first]), isOn: true)
        watch.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let two = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .microseconds(1700)) else { return }
        _ = watch.complete(two, read: ForkWatchStateTests.found([second]), isOn: true)
        #expect(watch.nextDue() == .seconds(1) + .milliseconds(10))
        let shared = ForkWatchStateTests.plan(&watch, at: .seconds(1) + .milliseconds(10))
        #expect(shared?.rereads == [first, second])
    }

    @Test func `a forked parent's sockets are read only when its facts changed, unless the budget has room for them`() {
        let recorded = Fixture.facts(Self.shell)
        // With room above the reserve the parent's sockets are read whatever it reads.
        var roomy = Self.watching(.unlimited)
        roomy.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        let read = roomy.plan(
            at: .seconds(1),
            knownPIDs: { [] },
            recorded: { _ in recorded },
            personUserID: Fixture.person,
            socketLimit: 100
        )
        #expect(read?.socketsIfChanged.isEmpty == true)
        // Without, only if what it reads differs from what the stream holds.
        var tight = Self.watching(WatchBudget(perSecond: 1, burst: 26, reserve: 20, perRound: 1))
        tight.note(ForkNotices(notices: [.forked(Self.shell)], dropped: 0))
        guard let plan = tight.plan(
            at: .seconds(1),
            knownPIDs: { [] },
            recorded: { _ in recorded },
            personUserID: Fixture.person,
            socketLimit: 100
        )
        else {
            Issue.record("The fork was not served")
            return
        }
        #expect(plan.socketsIfChanged == [Self.shell: recorded])
        let sockets = LimitedSockets([:])
        let same = ScriptedProcesses(list: Fixture.list([recorded]))
        _ = WatchRoundReading.read(plan, processes: same, sockets: sockets, watch: ScriptedForkWatch())
        #expect(sockets.askedAbout.isEmpty)
        let changed = ScriptedProcesses(list: Fixture.list([Fixture.facts(Self.shell, program: "example-other")]))
        _ = WatchRoundReading.read(plan, processes: changed, sockets: sockets, watch: ScriptedForkWatch())
        #expect(sockets.askedAbout == [Self.shell])
    }

    @Test func `children over what is left of the budget are counted and left to the pass`() {
        let shell = Self.shell
        let children = (11 ... 20).map { Fixture.key(Int32($0), started: Int64($0)) }
        let processes = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell)]
                + children.map { Fixture.facts($0, parent: shell) }))
        let plan = WatchRoundPlan(
            elapsed: .seconds(1),
            parents: [shell],
            rereads: [shell],
            exits: [],
            starts: [],
            roots: [shell: shell],
            known: [10],
            childRoom: 32,
            watchRoom: [shell: 256],
            personUserID: Fixture.person,
            socketLimit: 100,
            callRoom: 3 * ForkWatchState.Cost.child + 1
        )
        let read = WatchRoundReading.read(
            plan,
            processes: processes,
            sockets: LimitedSockets([:]),
            watch: ScriptedForkWatch(alive: Set(children))
        )
        #expect(read.children.count == 3)
        #expect(read.childrenOverLimit == 7)
        // The parent's listing and read and its sockets, and three children's reads, sockets, watches and listings.
        let cost = ForkWatchState.Cost.self
        #expect(read.calls == cost.forkedParent + cost.sockets + 3 * cost.child)
    }
}

/// A shell that forks without end: every millisecond it starts children, each living a few milliseconds, and the
/// watch is told of the fork. Counts every call a round makes through the seams.
final class ForkingShell: ProcessReader, SocketReader {
    let shell = Fixture.key(10)
    private let state = Mutex((now: 0, calls: 0, alive: [ProcessFacts](), program: "example-tool"))

    var calls: Int {
        state.withLock(\.calls)
    }

    /// The same process runs another program in its place, keeping its key.
    func replaceProgram(at now: Int) -> ForkNotice {
        state.withLock { $0.program = "example-\(now)" }
        return .execed(shell)
    }

    /// Moves to millisecond `now`: children started at least `life` milliseconds ago have exited, and `born` more
    /// start, whose keys it returns.
    func step(to now: Int, born: Int, life: Int) -> [ProcessKey] {
        state.withLock { state in
            state.now = now
            state.alive.removeAll { Int($0.key.startMicroseconds - Fixture.boot) / 1000 < now - life }
            var keys: [ProcessKey] = []
            for index in 0 ..< born {
                let pid = Int32(1000 + (now * born + index) % 90000)
                let key = ProcessKey(pid: pid, startMicroseconds: Fixture.boot + Int64(now) * 1000)
                state.alive.append(Fixture.facts(key, parent: shell))
                keys.append(key)
            }
            return keys
        }
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        state.withLock { Fixture.list([Fixture.facts(shell, program: $0.program)] + $0.alive) }
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0) }
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        state.withLock { state in
            state.calls += 1
            let found = pid == shell.pid ? Fixture.facts(shell, program: state.program)
                : state.alive.first { $0.key.pid == pid }
            return ProcessReading(pid: pid, facts: found.map { .success($0) } ?? .failure(.gone))
        }
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        state.withLock { state in
            state.calls += 1
            return .success(process == shell ? state.alive.map(\.key.pid) : [])
        }
    }

    func readSockets(of _: ProcessKey, limit _: Int) -> SocketsRead {
        state.withLock { $0.calls += 1 }
        return SocketsRead(reading: .complete([]), socketsRead: 0)
    }
}

/// The bound, on a scripted clock: whatever the watched shell does, what rounds cost over any span stays within the
/// budget's burst and what it gains in that span, and one round's overrun.
struct WatchBoundTests {
    /// With no births the shell runs a new program in its place every millisecond.
    @Test(arguments: [(1, 3), (4, 30), (20, 2), (1, 900), (0, 0)])
    func `over any span the rounds cost no more than the burst, what the budget gains, and one round`(
        born: Int,
        life: Int
    ) async {
        let budget = WatchBudget(perSecond: 2000, burst: 4000, reserve: 500, perRound: 10)
        let world = ForkingShell()
        let watch = ScriptedForkWatch()
        var driver = CoreDriver(forkWatch: ForkWatchState(budget: budget))
        driver.core.setProcessAttention(Attention(isWatched: true, focus: [world.shell]), at: .zero)
        driver.look(at: 0, [Fixture.facts(world.shell)])
        watch.live(world.shell)
        var spent: [(time: Int, cost: Int)] = []
        // Ten seconds, a step each 200 µs; a look each second. After each the test gives way, as `makeWorlds` does.
        for tick in 1 ... 50000 {
            let micros = tick * 200
            var notices: [ForkNotice] = []
            if micros % 1000 == 0, born == 0 {
                notices = [world.replaceProgram(at: micros)]
            } else if micros % 1000 == 0 {
                notices = [.forked(world.shell)]
                for key in world.step(to: micros / 1000, born: born, life: life) {
                    watch.live(key)
                }
            }
            if micros % 1_000_000 == 0 {
                driver.look(at: Double(micros) / 1e6, (try? world.readProcessList().get().processes
                        .compactMap { try? $0.facts.get() }) ?? [])
                await Task.yield()
                continue
            }
            let before = world.calls
            let rounds = driver.core.forkWatch.counts.rounds
            driver.round(at: Double(micros) / 1e6, processes: world, sockets: world, watch: watch, notices: notices)
            if driver.core.forkWatch.counts.rounds > rounds {
                spent.append((micros, world.calls - before + budget.perRound))
            }
        }
        #expect(spent.count > 100)
        let largest = spent.map(\.cost).max() ?? 0
        for window in [1, 10] {
            var start = 0
            var total = 0
            for end in spent.indices {
                total += spent[end].cost
                while spent[end].time - spent[start].time >= window * 1_000_000 {
                    total -= spent[start].cost
                    start += 1
                }
                let allowed = budget.burst + budget.perSecond * window + largest
                #expect(total <= allowed, "\(total) reads within \(window) s against \(allowed)")
                if total > allowed {
                    return
                }
            }
        }
    }
}
