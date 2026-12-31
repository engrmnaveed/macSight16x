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
    private let listFails = Mutex(false)

    init(_ facts: [ProcessFacts]) {
        self.facts = Mutex(facts)
    }

    func set(_ facts: [ProcessFacts]) {
        self.facts.withLock { $0 = facts }
    }

    /// Makes the process list fail to be read, as a look's whole list can, or be read again.
    func setListFails(_ fails: Bool) {
        listFails.withLock { $0 = fails }
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        guard !listFails.withLock({ $0 }) else { return .failure(.notSupported) }
        return Fixture.list(facts.withLock { $0 })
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
/// test lets it go, as a read that takes long. A held read does not answer cancellation, as a real one does not.
final class GatedReads: SamplingReadQueue {
    private struct State {
        var holdNext = false
        var held: CheckedContinuation<Void, Never>?
        var calls = 0
    }

    private let state = WatchedState(State())

    /// Holds the next read until `release()`.
    func holdNext() {
        state.update { $0.holdNext = true }
    }

    /// Waits until a read is held; `false` when the test is cancelled first.
    func waitUntilHolding() async -> Bool {
        await state.wait { $0.held != nil }
    }

    /// Lets the held read go on.
    func release() {
        let held = state.update { state -> CheckedContinuation<Void, Never>? in
            defer { state.held = nil }
            return state.held
        }
        held?.resume()
    }

    /// Whether a read is held now.
    var isHolding: Bool {
        state.now.held != nil
    }

    var calls: Int {
        state.now.calls
    }

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        let hold = state.update { state -> Bool in
            state.calls += 1
            defer { state.holdNext = false }
            return state.holdNext
        }
        let value = work()
        if hold {
            await withCheckedContinuation { continuation in
                state.update { $0.held = continuation }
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
@Suite(.hangCeiling)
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
        let signing = NotedSigning()
        let provider: SamplingProvider

        init(budget: WatchBudget = .proposed) {
            provider = SamplingProvider(
                configuration: Fixture.configuration(),
                processes: processes,
                sockets: LimitedSockets([SamplingProviderForkWatchTests.child: [Fixture.connected(1)]]),
                signing: signing,
                queue: reads,
                clock: clock,
                forkWatch: watch,
                forkWatchState: ForkWatchState(budget: budget)
            )
        }

        /// Takes the opening, before the first look so that it is the marker alone, turns the provider on with the
        /// shell as its focus, takes the first look, and waits until the round after it has started watching the shell.
        func start(_ iterator: inout AsyncStream<ProcessEvent>.Iterator) async -> Bool {
            await provider.setProcessAttention(Attention(
                isWatched: false,
                focus: [SamplingProviderForkWatchTests.shell]
            ))
            guard await iterator.next() == .resynchronized else { return false }
            await provider.switchOn()
            guard await iterator.next()?.summary == "appeared 10" else { return false }
            // A round begins only after the look's own time: the round that starts watching the shell comes once the
            // clock moves.
            clock.advance(to: SamplingProviderForkWatchTests.origin + .milliseconds(1))
            // The round's reads run off the provider's actor: wait until the round has completed, not only read.
            guard await signing.waitForPasses(2) else { return false }
            return await provider.forkWatchCounts.rounds == 1 && watch.watched == [SamplingProviderForkWatchTests.shell]
        }

        /// Leaves a notice with the watch and runs to its end what the watch's wake starts in the provider, so the test
        /// can say at once what the notice did not do. The other tests post theirs, and the watch wakes the provider.
        /// It runs in a task of its own: a round that should not have begun can meet a read the test holds, which does
        /// not answer cancellation, and the test would never end, nor let the read go.
        func postAndServe(_ notice: ForkNotice) async {
            watch.leave(notice)
            let served = Task { [provider] in await provider.noticesArrived() }
            #expect(await value(of: served) != nil)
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
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(310)))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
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
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(310)))
        setup.processes.set([Fixture.facts(Self.shell, program: "example-other")])
        setup.clock.advance(to: Self.origin + .milliseconds(310))
        let gone = await Self.take(1, from: &iterator)
        #expect(gone.map(\.summary) == ["exited 11"])
        if case let .exited(process)? = gone.first {
            #expect(process.exit == ProcessExit(time: Fixture.start.addingTimeInterval(0.31), isExact: false))
        }
        #expect(await setup.provider.forkWatchCounts.polls == 1)
        // Nothing more to poll: only the look's timer waits.
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        #expect(setup.clock.waiting == [Self.origin + .seconds(5)])
        await setup.provider.switchOff()
    }

    @Test func `a polled child that runs another program is read then, not at its next slot`() async {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.processes.set([Fixture.facts(Self.shell), Fixture.facts(Self.child, parent: Self.shell)])
        setup.watch.post(.forked(Self.shell))
        _ = await Self.take(1, from: &iterator)
        setup.clock.advance(to: Self.origin + .milliseconds(303))
        setup.processes.set([
            Fixture.facts(Self.shell),
            Fixture.facts(Self.child, parent: Self.shell, program: "example-other"),
        ])
        setup.watch.post(.execed(Self.child))
        let changed = await Self.take(1, from: &iterator)
        #expect(changed.map(\.summary) == ["changed 11"])
        if case let .changed(process)? = changed.first {
            #expect(process.lastSeen == Fixture.start.addingTimeInterval(0.303))
        }
        // Its poll keeps its slot.
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(310)))
        #expect(await setup.provider.forkWatchCounts.polls == 0)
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
        #expect(await setup.reads.waitUntilHolding())
        // The look's reads are held: a fork now is noticed, and waits.
        setup.processes.set([
            Fixture.facts(Self.shell, program: "example-b"),
            Fixture.facts(Self.child, parent: Self.shell),
        ])
        await setup.postAndServe(.forked(Self.shell))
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
        #expect(await setup.reads.waitUntilHolding())
        let callsDuringRound = setup.reads.calls
        // The look's slot comes while the round's reads are held: it waits, and reads nothing yet. The first thing it
        // does is read the clock.
        setup.clock.advance(to: Self.origin + .seconds(5))
        #expect(await setup.clock.waitUntilRead())
        #expect(await setup.provider.looksWaiting == 1)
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

    @Test func `stopping joins a fork watch round already reading`() async throws {
        let setup = Setup()
        let events: AsyncStream<ProcessEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        try #require(await setup.start(&iterator))
        setup.clock.advance(to: Self.origin + .milliseconds(300))
        setup.reads.holdNext()
        setup.watch.post(.forked(Self.shell))
        try #require(await setup.reads.waitUntilHolding())
        let stopped = Task { await setup.provider.roundAtStop() }
        while await setup.provider.status.isOn, !Task.isCancelled {
            await Task.yield()
        }
        #expect(await setup.provider.roundInFlight)
        setup.reads.release()
        #expect(await stopped.value == false)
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
        // Both timers sleep: the poll's, for the child's next read, and the look's. Turning off lets go of both.
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .milliseconds(310)))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        await setup.provider.switchOff()
        #expect(Set(setup.watch.stopped) == [Self.shell, Self.child])
        #expect(setup.watch.watched.isEmpty)
        #expect(setup.clock.waiting.isEmpty)
        // A notice after that starts nothing and stays with the watch, at a time when a round could begin were it on.
        setup.clock.advance(to: Self.origin + .milliseconds(400))
        await setup.postAndServe(.forked(Self.shell))
        #expect(setup.watch.waiting == 1)
        #expect(await setup.provider.forkWatchCounts.rounds == 2)
        #expect(await setup.provider.pollDeadline == nil)
    }
}

private extension SamplingProvider {
    /// Read on the provider's actor before the released round can run again.
    func roundAtStop() async -> Bool {
        await stopAndWait()
        return roundInFlight
    }
}
