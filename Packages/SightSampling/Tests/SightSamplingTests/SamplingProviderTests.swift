// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Synchronization
import Testing

/// Runs reads at once, on the caller.
struct InlineReads: SamplingReadQueue {
    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        work()
    }
}

/// A signing planner that reads nothing: it notes each plan and what it was told to forget.
final class NotedSigning: SigningPlanner {
    private struct State {
        var plans: [(Int, SigningBudget)] = []
        var forgotten: [ProcessKey] = []
        var passes = 0
    }

    private let state = WatchedState(State())
    let known: [ProcessKey: SignatureReading]

    init(known: [ProcessKey: SignatureReading] = [:]) {
        self.known = known
    }

    func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan {
        state.update { $0.plans.append((requests.count, budget)) }
        return SigningPlan(checks: [], deferred: requests.count)
    }

    func results() -> SigningResults {
        SigningResults(signatures: known)
    }

    func forget(_ keys: [ProcessKey]) {
        state.update { state in
            state.forgotten += keys
            state.passes += 1
        }
    }

    var budgets: [SigningBudget] {
        state.now.plans.map(\.1)
    }

    var forgotten: [ProcessKey] {
        state.now.forgotten
    }

    /// How many passes the provider has ended, looks and the fork watch's rounds together: at the end of each it says
    /// what to forget, also when that is nothing.
    var passes: Int {
        state.now.passes
    }

    /// Waits until the provider has ended `count` passes; `false` when the test is cancelled first. It says so on its
    /// actor, so what the pass changed there is seen by whoever asks the actor next.
    func waitForPasses(_ count: Int) async -> Bool {
        await state.wait { $0.passes >= count }
    }
}

/// A process list the test changes between looks.
final class ChangingProcesses: ProcessReader {
    private let list: Mutex<Result<ProcessList, ReadFailure>>

    init(_ facts: [ProcessFacts]) {
        list = Mutex(Fixture.list(facts))
    }

    func set(_ facts: [ProcessFacts]) {
        list.withLock { $0 = Fixture.list(facts) }
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        list.withLock { $0 }
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0) }
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        ProcessReading(pid: pid, facts: .failure(.gone))
    }

    func readChildren(of _: ProcessKey) -> Result<[Int32], ReadFailure> {
        .success([])
    }
}

/// The provider itself on scripted seams and a clock moved by hand: the timer's rules, both seams, the signing queue,
/// and streams that start and end. Each test has a time limit, the suite's, so a provider that stops looking or never
/// wakes a subscriber fails its test, by name, instead of hanging the run.
@Suite(.hangCeiling)
struct SamplingProviderTests {
    static let origin = Duration.seconds(100)
    static let tool = Fixture.key(40, started: 3)
    static let watched = Attention(isWatched: true, focus: [])

    struct Setup {
        let clock = SteppedClock(continuous: SamplingProviderTests.origin)
        let processes = ChangingProcesses([Fixture.facts(SamplingProviderTests.tool)])
        let signing: NotedSigning
        let provider: SamplingProvider

        init(signing: NotedSigning = NotedSigning()) {
            self.signing = signing
            provider = SamplingProvider(
                configuration: Fixture.configuration(),
                processes: processes,
                sockets: LimitedSockets([SamplingProviderTests.tool: [Fixture.connected(1)]]),
                signing: signing,
                queue: InlineReads(),
                clock: clock
            )
        }
    }

    @Test func `it looks only once on: at once, then on its grid, and a subscriber gets its opening first`() async {
        let setup = Setup()
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        #expect(await iterator.next() == .resynchronized)
        #expect(setup.clock.asked.isEmpty)
        await setup.provider.switchOn()
        #expect(await iterator.next()?.summary == "appeared 10")
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        setup.processes.set([Fixture.facts(Self.tool, program: "example-other")])
        let processes: AsyncStream<ProcessEvent> = setup.provider.events()
        var processIterator = processes.makeAsyncIterator()
        #expect(await processIterator.next()?.summary == "appeared 40")
        #expect(await processIterator.next() == .resynchronized)
        setup.clock.advance(to: Self.origin + .seconds(5))
        #expect(await processIterator.next()?.summary == "changed 40")
        #expect(await setup.provider.looksCompleted == 2)
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(10)))
    }

    @Test func `a change of attention sets the timer again: watched, the next look comes within a second`() async {
        let setup = Setup()
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        await setup.provider.switchOn()
        _ = await iterator.next()
        _ = await iterator.next()
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        setup.clock.advance(to: Self.origin + .milliseconds(200))
        await setup.provider.setConnectionAttention(Self.watched)
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(1)))
        #expect(setup.clock.waiting == [Self.origin + .seconds(1)])
        let before: ProviderCapabilities = await setup.provider.capabilities()
        #expect(before.interval == .seconds(5))
        setup.clock.advance(to: Self.origin + .seconds(1))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(2)))
        let capabilities: ProviderCapabilities = await setup.provider.capabilities()
        #expect(capabilities.interval == .seconds(1))
        let processCapabilities: ProcessCapabilities = await setup.provider.capabilities()
        #expect(processCapabilities.interval == .seconds(1))
    }

    @Test func `a timer that fires early is refused by the schedule, changes nothing, and is set again`() async {
        let setup = Setup()
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        await setup.provider.switchOn()
        _ = await iterator.next()
        _ = await iterator.next()
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        // Set the timer again with the next sleep waking at once: the look it starts is early and refused.
        setup.clock.wakeNextEarly()
        await setup.provider.setConnectionAttention(.background)
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        #expect(await setup.provider.looksCompleted == 1)
    }

    @Test func `a timer set again after one fired and before its look leaves one timer set, never an orphan`() async {
        let setup = Setup()
        await setup.provider.switchOn()
        guard await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)) else {
            Issue.record("The first look did not set the timer")
            return
        }
        // The timer is set again and fires at once, early. After it fires and before its look runs, attention changes
        // once more and sets the timer again. The early look is refused, and that last timer must be the only one.
        let provider = setup.provider
        let timers = setup.clock.asked.count
        setup.clock.afterNextWake { await provider.setConnectionAttention(.background) }
        setup.clock.wakeNextEarly()
        await setup.provider.setConnectionAttention(.background)
        // Two more timers were set: the one that fired early, and the last.
        #expect(await setup.clock.waitForSleeps(timers + 2))
        #expect(setup.clock.waiting == [Self.origin + .seconds(5)])
        // A timer that fired after another took its place does nothing: it does not so much as read the clock, and the
        // timer set now is still the provider's, which lets go of it when it sets the next. No timer has number 0.
        let reads = setup.clock.readsSinceMoved
        await setup.provider.fired(0)
        #expect(setup.clock.readsSinceMoved == reads)
        await setup.provider.setConnectionAttention(.background)
        #expect(await setup.clock.waitForSleeps(timers + 3))
        #expect(setup.clock.waiting == [Self.origin + .seconds(5)])
        setup.clock.advance(to: Self.origin + .seconds(5))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(10)))
        #expect(await setup.provider.looksCompleted == 2)
        #expect(setup.clock.waiting == [Self.origin + .seconds(10)])
    }

    @Test func `turned off, it does not look; turned on again, its next look sends a gap for the time it was off`(
    ) async {
        let setup = Setup()
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        // Asked before the first look, so its opening is the marker alone.
        #expect(await iterator.next() == .resynchronized)
        await setup.provider.switchOn()
        #expect(await iterator.next()?.summary == "appeared 10")
        // The first look completed: it says so after its events.
        #expect(await iterator.next() == .lookedAt(Fixture.at(0)))
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        await setup.provider.switchOff()
        #expect(setup.clock.waiting.isEmpty)
        let capabilities: ProviderCapabilities = await setup.provider.capabilities()
        #expect(capabilities.unreadableProcesses == .known(0))
        setup.clock.advance(to: Self.origin + .seconds(60))
        #expect(await setup.provider.looksCompleted == 1)
        await setup.provider.switchOn()
        guard case let .gap(gap) = await iterator.next() else {
            Issue.record("No gap after being turned on again")
            return
        }
        #expect(gap.reason == .switchedOff)
        #expect(gap.from == Fixture.at(0))
        #expect(gap.to == Fixture.at(60))
    }

    /// While a program of the first look is still to be asked for, the budget is the first pass's; with every one
    /// known at the first look, it is the ordinary one from there on.
    @Test(arguments: [false, true])
    func `each look drives the signing queue with the interval's budget`(isKnown: Bool) async {
        let reading = SignatureReading(
            identity: Fixture.signing("tool"),
            path: ObservedString("/opt/example/bin/example-tool")
        )
        let setup = Setup(signing: NotedSigning(known: isKnown ? [Self.tool: reading] : [:]))
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        await setup.provider.switchOn()
        _ = await iterator.next()
        _ = await iterator.next()
        let budget = isKnown ? SigningBudget.proposed(for: .seconds(5)) : .firstPass(for: .seconds(5))
        #expect(setup.signing.budgets == [budget])
    }

    @Test func `the signatures known reach the look's records, and the queue forgets what the table let go`() async {
        let reading = SignatureReading(
            identity: Fixture.signing("tool"),
            path: ObservedString("/opt/example/bin/example-tool")
        )
        let setup = Setup(signing: NotedSigning(known: [Self.tool: reading]))
        await setup.provider.switchOn()
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5)))
        #expect(await setup.provider.state.runningProcesses.first?.signing == .known(Fixture.signing("tool")))
        // The tool exits; a shell that runs another program at each look keeps the table's time moving, and once
        // nothing names the tool and its minute is up, the table lets it go and the queue is told to forget it.
        let shell = Fixture.key(10)
        for look in 1 ... 16 {
            setup.processes.set([Fixture.facts(shell, program: "example-\(look)")])
            setup.clock.advance(to: Self.origin + .seconds(5 * look))
            #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5 * (look + 1))))
        }
        #expect(setup.signing.forgotten.contains(Self.tool))
    }

    @Test func `streams from both seams keep their contracts over many looks`() async {
        let setup = Setup()
        let connections: AsyncStream<ConnectionEvent> = setup.provider.events()
        let processes: AsyncStream<ProcessEvent> = setup.provider.events()
        var connectionIterator = connections.makeAsyncIterator()
        var processIterator = processes.makeAsyncIterator()
        var connectionAudit = ConnectionStreamAudit(capabilities: .sampling)
        var processAudit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
        // A subscriber joins when it first asks: both take their opening, the marker alone, before the first look.
        var connectionEvents: [String] = []
        var processEvents: [String] = []
        if let event = await connectionIterator.next() {
            connectionAudit.check(event)
            connectionEvents.append(event.summary)
        }
        if let event = await processIterator.next() {
            processAudit.check(event)
            processEvents.append(event.summary)
        }
        await setup.provider.switchOn()
        for look in 1 ... 6 {
            #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(5 * look)))
            setup.processes.set(look.isMultiple(of: 2) ? [Fixture.facts(Self.tool)] : [])
            setup.clock.advance(to: Self.origin + .seconds(5 * look))
        }
        #expect(await setup.clock.waitForSleeper(at: Self.origin + .seconds(35)))
        // The tool and its connection appeared, then ended at the next look; read alive again under the key the stream
        // ended, it is counted and never reported again.
        // Each look's events end with the event that says it completed.
        for _ in 0 ..< 4 {
            guard let event = await connectionIterator.next() else { break }
            connectionAudit.check(event)
            connectionEvents.append(event.summary)
        }
        for _ in 0 ..< 2 {
            guard let event = await processIterator.next() else { break }
            processAudit.check(event)
            processEvents.append(event.summary)
        }
        #expect(connectionEvents == ["resynchronized", "appeared 10", "looked", "ended 10", "looked"])
        #expect(processEvents == ["resynchronized", "appeared 40", "exited 40"])
        #expect(connectionAudit.violations.isEmpty && connectionAudit.finish() == nil)
        #expect(processAudit.violations.isEmpty && processAudit.finish() == nil)
        #expect(await setup.provider.looksCompleted == 7)
    }
}
