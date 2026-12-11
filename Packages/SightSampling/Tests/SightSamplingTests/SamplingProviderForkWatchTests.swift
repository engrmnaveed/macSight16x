// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Synchronization
import Testing

/// A process tree the test changes between looks: what a look lists and what the fork watch reads.
final class TreeProcesses: ProcessReader {
    private let facts: Mutex<[ProcessFacts]>

    init(_ facts: [ProcessFacts]) {
        self.facts = Mutex(facts)
    }

    func set(_ facts: [ProcessFacts]) {
        self.facts.withLock { $0 = facts }
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        Fixture.list(facts.withLock { $0 })
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0) }
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        guard let found = facts.withLock({ $0.first { $0.key.pid == pid } }) else {
            return ProcessReading(pid: pid, facts: .failure(.gone))
        }
        return ProcessReading(pid: pid, facts: .success(found))
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        .success(facts.withLock { $0.filter { $0.parent == .known(process) }.map(\.key.pid) })
    }
}

/// A read queue that runs reads at once, on the caller; one the test holds reads at once too, but returns only when the
/// test lets it go, as a read that takes long.
final class GatedReads: SamplingReadQueue {
    private struct State {
        var holdNext = false
        var held: CheckedContinuation<Void, Never>?
        var calls = 0
    }

    private let state = Mutex(State())

    /// Holds the next read until `release()`.
    func holdNext() {
        state.withLock { $0.holdNext = true }
    }

    /// Lets the held read go on.
    func release() {
        let held = state.withLock { state -> CheckedContinuation<Void, Never>? in
            defer { state.held = nil }
            return state.held
        }
        held?.resume()
    }

    /// Whether a read is held now.
    var isHolding: Bool {
        state.withLock { $0.held != nil }
    }

    var calls: Int {
        state.withLock(\.calls)
    }

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        let hold = state.withLock { state -> Bool in
            state.calls += 1
            defer { state.holdNext = false }
            return state.holdNext
        }
        let value = work()
        if hold {
            await withCheckedContinuation { continuation in
                state.withLock { $0.held = continuation }
            }
        }
        return value
    }
}

/// A read queue that runs reads at once, on the caller, and notes the priority of the task that asked for each.
final class PriorityNotingReads: SamplingReadQueue {
    private let noted = Mutex<[TaskPriority]>([])

    var priorities: [TaskPriority] {
        noted.withLock { $0 }
    }

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        let priority = Task.currentPriority
        noted.withLock { $0.append(priority) }
        return work()
    }
}

/// The provider with a scripted fork watch on a clock moved by hand: rounds between looks, notices that wait for a
/// look, a look that waits for a round, and a poll timer that is not the look's.
@Suite(.timeLimit(.minutes(1)))
struct SamplingProviderForkWatchTests {
    static let origin = Duration.seconds(100)
    static let shell = Fixture.key(10)
    static let child = Fixture.key(11, started: 2)

    struct Setup {
        let clock = SteppedClock(continuous: SamplingProviderForkWatchTests.origin)
        let processes = TreeProcesses([Fixture.facts(SamplingProviderForkWatchTests.shell)])
        let watch = ScriptedForkWatch(alive: [
            SamplingProviderForkWatchTests.shell,
            SamplingProviderForkWatchTests.child,
        ])
        let reads = GatedReads()
        let provider: SamplingProvider

        init(budget: WatchBudget = .proposed) {
            provider = SamplingProvider(
                configuration: Fixture.configuration(),
                processes: processes,
                sockets: LimitedSockets([SamplingProviderForkWatchTests.child: [Fixture.connected(1)]]),
                signing: NotedSigning(),
                queue: reads,
                clock: clock,
                forkWatch: watch,
                forkWatchState: ForkWatchState(budget: budget)
            )
        }

        /// Turns the provider on with the shell as its focus, takes the opening and the first look, and waits until the
        /// round after that look has started watching the shell.
        func start(_ iterator: inout AsyncStream<ProcessEvent>.Iterator) async -> Bool {
            await provider.setProcessAttention(Attention(
                isWatched: false,
                focus: [SamplingProviderForkWatchTests.shell]
            ))
            await provider.switchOn()
            guard await iterator.next() == .resynchronized, await iterator.next()?.summary == "appeared 10" else {
                return false
            }
            // A round begins only after the look's own time: the round that starts watching the shell comes once the
            // clock moves.
            clock.advance(to: SamplingProviderForkWatchTests.origin + .milliseconds(1))
            // The round's reads run off the provider's actor: wait until the round has completed, not only read.
            for _ in 0 ..< 500 where await provider.forkWatchCounts.rounds < 1 {
                try? await Task.sleep(for: .milliseconds(10))
            }
            return await provider.forkWatchCounts.rounds == 1 && watch.watched == [SamplingProviderForkWatchTests.shell]
        }
    }

    /// Takes events until `count` are taken.
    static func take(_ count: Int, from iterator: inout AsyncStream<ProcessEvent>.Iterator) async -> [ProcessEvent] {
        var taken: [ProcessEvent] = []
        while taken.count < count, let event = await iterator.next() {
            taken.append(event)
        }
        return taken
    }

    @Test func `a fork between looks is read at once, and its child reported at the round's moment`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.watch.post(.forked(Self.shell))
        let found = await Self.take(1, from: &iterator)
        #expect(found.map(\.summary) == ["appeared 11"])
        if case let .appeared(process)? = found.first {
            #expect(process.firstSeen == Fixture.start.addingTimeInterval(0.3))
        }
        #expect(setup.watch.watched == [Self.shell, Self.child])
        #expect(await setup.provider.forkWatchCounts.childrenRead == 1)
        // The look's timer still waits for its slot; the poll timer for the child's next read.
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(302)))
        #expect(setup.clock.waiting.contains(Self.origin + .seconds(5)))
        await setup.provider.switchOff()
    }

    @Test func `a child is polled on the fork watch's own timer, and its exit reported by the poll that finds it gone`(
    ) async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.watch.post(.forked(Self.shell))
        _ = await Self.take(1, from: &iterator)
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(302)))
        setup.processes.set([Fixture.facts(Self.shell, program: "example-other")])
        setup.clock.advance(to: Self.origin + .milliseconds(302))
        let gone = await Self.take(1, from: &iterator)
        #expect(gone.map(\.summary) == ["exited 11"])
        if case let .exited(process)? = gone.first {
            #expect(process.exit == ProcessExit(time: Fixture.start.addingTimeInterval(0.302), isExact: false))
        }
        #expect(await setup.provider.forkWatchCounts.polls == 1)
        // Nothing more to poll: only the look's timer waits.
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        #expect(setup.clock.waiting == [Self.origin + .seconds(5)])
        await setup.provider.switchOff()
    }

    @Test func `a notice received during a look waits until the look ends, and its round comes after it`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        let roundsBefore = await setup.provider.forkWatchCounts.rounds
        setup.reads.holdNext()
        setup.processes.set([Fixture.facts(Self.shell, program: "example-b")])
        setup.clock.advance(to: Self.origin + .seconds(5))
        #expect(await eventually { setup.reads.isHolding })
        // The look's reads are held: a fork now is noticed, and waits.
        setup.processes.set([
            Fixture.facts(Self.shell, program: "example-b"),
            Fixture.facts(Self.child, parent: Self.shell),
        ])
        setup.watch.post(.forked(Self.shell))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await setup.provider.forkWatchCounts.rounds == roundsBefore)
        setup.clock.advance(to: Self.origin + .seconds(5) + .milliseconds(10))
        setup.reads.release()
        let taken = await Self.take(2, from: &iterator)
        // The look read the list before the child was there, and its events come first; the round reports the child.
        #expect(taken.map(\.summary) == ["changed 10", "appeared 11"])
        let moments = taken.map { event -> Date? in
            switch event {
            case let .appeared(process), let .changed(process): process.lastSeen
            default: nil
            }
        }
        #expect(moments == [Fixture.start.addingTimeInterval(5), Fixture.start.addingTimeInterval(5.01)])
        await setup.provider.switchOff()
    }

    @Test func `a look that comes due during a round waits for it, and its moment comes after the round's`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(4990))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.reads.holdNext()
        setup.watch.post(.forked(Self.shell))
        #expect(await eventually { setup.reads.isHolding })
        let callsDuringRound = setup.reads.calls
        // The look's slot comes while the round's reads are held: it waits, and reads nothing yet.
        setup.clock.advance(to: Self.origin + .seconds(5))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(setup.reads.calls == callsDuringRound)
        setup.processes.set([
            Fixture.facts(Self.shell, program: "example-c"),
            Fixture.facts(Self.child, parent: Self.shell),
        ])
        setup.reads.release()
        let taken = await Self.take(2, from: &iterator)
        #expect(taken.map(\.summary) == ["appeared 11", "changed 10"])
        let moments = taken.map { event -> Date? in
            switch event {
            case let .appeared(process), let .changed(process): process.lastSeen
            default: nil
            }
        }
        #expect(moments == [Fixture.start.addingTimeInterval(4.99), Fixture.start.addingTimeInterval(5)])
        await setup.provider.switchOff()
    }

    @Test func `with the budget spent, notices stay with the watch, which wakes no one, until the budget refills`(
    ) async {
        // A round costs 30, a fork's listing and read 5: the round that starts watching the shell, at 1 ms, spends 35
        // of
        // the 60, and the budget refills 100 a second.
        let setup = Setup(budget: WatchBudget(perSecond: 100, burst: 60, reserve: 0, perRound: 30))
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        // Another account's child: read once, and not polled.
        let child = Fixture.facts(Self.child, parent: Self.shell, owner: Fixture.other)
        setup.processes.set([Fixture.facts(Self.shell), child])
        setup.watch.post(.forked(Self.shell))
        #expect(await Self.take(1, from: &iterator).map(\.summary) == ["appeared 11"])
        // That round and its seven reads leave 17.9: a fork now is left with the watch until 35 are held.
        setup.watch.post(.forked(Self.shell))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(471)))
        #expect(setup.watch.waiting == 1)
        let rounds = await setup.provider.forkWatchCounts.rounds
        setup.clock.advance(to: Self.origin + .milliseconds(471))
        #expect(await eventually { setup.watch.waiting == 0 })
        for _ in 0 ..< 500 where await setup.provider.forkWatchCounts.rounds == rounds {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(await setup.provider.forkWatchCounts.rounds == rounds + 1)
        await setup.provider.switchOff()
    }

    @Test func `rounds run at the default priority, above the looks' and not above the person's own work`() async {
        let setup = Setup()
        let rounds = PriorityNotingReads()
        let provider = SamplingProvider(
            configuration: Fixture.configuration(),
            processes: setup.processes,
            sockets: LimitedSockets([:]),
            signing: NotedSigning(),
            queue: setup.reads,
            clock: setup.clock,
            forkWatch: setup.watch,
            roundQueue: rounds
        )
        await provider.setProcessAttention(Attention(isWatched: false, focus: [Self.shell]))
        await provider.switchOn()
        let events: AsyncStream<ProcessEvent> = provider.events()
        var iterator = events.makeAsyncIterator()
        _ = await Self.take(2, from: &iterator)
        // The round that starts watching runs on the poll timer, the fork's on the watch's wake.
        setup.clock.advance(to: Self.origin + .milliseconds(1))
        #expect(await eventually { setup.watch.watched == [Self.shell] })
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.watch.post(.forked(Self.shell))
        #expect(await Self.take(1, from: &iterator).map(\.summary) == ["appeared 11"])
        #expect(rounds.priorities.count >= 2)
        #expect(rounds.priorities.allSatisfy { $0 == .medium }, "\(rounds.priorities)")
        await provider.switchOff()
    }

    @Test func `a look that waited for a round and may not begin still has the notices that came in served`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        let second = Fixture.key(12, started: 3)
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.reads.holdNext()
        setup.watch.post(.forked(Self.shell))
        #expect(await eventually { setup.reads.isHolding })
        // A look called now, before its slot, waits for the round; a fork meanwhile wakes no one, a round running.
        let look = Task { await setup.provider.look() }
        for _ in 0 ..< 200 where await setup.provider.looksWaiting == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        setup.processes.set([
            Fixture.facts(Self.shell),
            Fixture.facts(Self.child, parent: Self.shell),
            Fixture.facts(second, parent: Self.shell),
        ])
        setup.watch.post(.forked(Self.shell))
        setup.reads.release()
        await look.value
        // The look was not due and did not begin; the fork is served all the same, long before the next look: a round
        // is set for a microsecond after the one just run.
        let soon = Self.origin + .milliseconds(300) + .microseconds(1)
        #expect(await setup.clock.waitForSleeper(at: soon))
        setup.clock.advance(to: soon)
        var served = false
        for _ in 0 ..< 200 where !served {
            served = await setup.provider.state.runningProcesses.contains { $0.key == second }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(served)
        #expect(await setup.provider.looksCompleted == 1)
        await setup.provider.switchOff()
    }

    @Test func `with no fork watch the provider runs no rounds and counts no failures`() async {
        let clock = SteppedClock(continuous: Self.origin)
        let provider = SamplingProvider(
            configuration: Fixture.configuration(),
            processes: TreeProcesses([Fixture.facts(Self.shell)]),
            sockets: LimitedSockets([:]),
            signing: NotedSigning(),
            queue: GatedReads(),
            clock: clock
        )
        await provider.setProcessAttention(Attention(isWatched: true, focus: [Self.shell]))
        await provider.switchOn()
        for second in 1 ... 3 {
            #expect(await clock.waitForSleeper(at: Self.origin + .seconds(second)))
            clock.advance(to: Self.origin + .seconds(second))
        }
        for _ in 0 ..< 200 where await provider.looksCompleted < 4 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(await provider.looksCompleted == 4)
        #expect(await provider.forkWatchCounts == ForkWatchCounts())
        await provider.switchOff()
    }

    @Test func `turned off, the provider stops watching everything and sets no poll timer`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.watch.post(.forked(Self.shell))
        _ = await Self.take(1, from: &iterator)
        await setup.provider.switchOff()
        #expect(Set(setup.watch.stopped) == [Self.shell, Self.child])
        #expect(setup.watch.watched.isEmpty)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(setup.clock.waiting.isEmpty)
        // A notice after that wakes nothing.
        setup.watch.post(.forked(Self.shell))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(await setup.provider.forkWatchCounts.rounds == 2)
    }
}

/// Waits, up to five seconds, until `condition` holds.
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0 ..< 500 {
        if condition() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
