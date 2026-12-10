// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Synchronization
import Testing

/// A clock the test moves by hand, whose sleepers wake when it reaches their deadline. With `wakesEarly`, the next
/// sleeper wakes at once, as a timer that fires before its time.
final class SteppedClock: SamplingClock {
    private struct Sleeper {
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now: Duration
        var sleepers: [UInt64: Sleeper] = [:]
        var nextToken: UInt64 = 0
        var wakesEarly = false
        var asked: [Duration] = []
    }

    private let state: Mutex<State>

    init(continuous: Duration) {
        state = Mutex(State(now: continuous))
    }

    func wallTime() -> Date {
        Fixture.start
    }

    func continuousTime() -> Duration {
        state.withLock(\.now)
    }

    func sleep(until deadline: Duration, tolerance _: Duration) async throws {
        let token = state.withLock { state -> UInt64 in
            state.nextToken += 1
            return state.nextToken
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                wait(token, until: deadline, continuation)
            }
        } onCancel: {
            let sleeper = state.withLock { $0.sleepers.removeValue(forKey: token) }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Wakes the sleeper at once if its task is cancelled, its deadline has come, or the clock is to wake it early;
    /// otherwise keeps it until `advance(to:)` reaches its deadline.
    private func wait(_ token: UInt64, until deadline: Duration, _ continuation: CheckedContinuation<Void, any Error>) {
        if Task.isCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        let wakeNow = state.withLock { state -> Bool in
            state.asked.append(deadline)
            if deadline <= state.now || state.wakesEarly {
                state.wakesEarly = false
                return true
            }
            state.sleepers[token] = Sleeper(deadline: deadline, continuation: continuation)
            return false
        }
        if wakeNow {
            continuation.resume()
        }
    }

    /// Moves the clock to `time` and wakes every sleeper whose deadline it reached.
    func advance(to time: Duration) {
        let woken = state.withLock { state -> [Sleeper] in
            state.now = max(state.now, time)
            let due = state.sleepers.filter { $0.value.deadline <= state.now }
            for token in due.keys {
                state.sleepers[token] = nil
            }
            return Array(due.values)
        }
        woken.forEach { $0.continuation.resume() }
    }

    /// Lets the next sleeper wake at once, before its deadline.
    func wakeNextEarly() {
        state.withLock { $0.wakesEarly = true }
    }

    /// The deadlines of the sleepers now waiting.
    var waiting: [Duration] {
        state.withLock { $0.sleepers.values.map(\.deadline).sorted() }
    }

    /// Every deadline asked for, in order.
    var asked: [Duration] {
        state.withLock(\.asked)
    }

    /// Waits until a sleeper waits for `deadline`, or a second has passed.
    func waitForSleeper(at deadline: Duration) async -> Bool {
        for _ in 0 ..< 1000 {
            if waiting.contains(deadline) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

/// Runs reads at once, on the caller.
struct InlineReads: SamplingReadQueue {
    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        work()
    }
}

/// A signing planner that reads nothing: it notes each plan and what it was told to forget.
final class NotedSigning: SigningPlanner {
    private let state = Mutex<(plans: [(Int, SigningBudget)], forgotten: [ProcessKey])>(([], []))
    let known: [ProcessKey: SignatureReading]

    init(known: [ProcessKey: SignatureReading] = [:]) {
        self.known = known
    }

    func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan {
        state.withLock { $0.plans.append((requests.count, budget)) }
        return SigningPlan(checks: [], deferred: requests.count)
    }

    func signatures() -> [ProcessKey: SignatureReading] {
        known
    }

    func forget(_ keys: [ProcessKey]) {
        state.withLock { $0.forgotten += keys }
    }

    var budgets: [SigningBudget] {
        state.withLock { $0.plans.map(\.1) }
    }

    var forgotten: [ProcessKey] {
        state.withLock(\.forgotten)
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
/// and streams that start and end.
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

    @Test func `turned off, it does not look; turned on again, its next look sends a gap for the time it was off`(
    ) async {
        let setup = Setup()
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        await setup.provider.switchOn()
        _ = await iterator.next()
        _ = await iterator.next()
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

    @Test func `each look drives the signing queue with the interval's budget`() async {
        let setup = Setup()
        let events: AsyncStream<ConnectionEvent> = setup.provider.events()
        var iterator = events.makeAsyncIterator()
        await setup.provider.switchOn()
        _ = await iterator.next()
        _ = await iterator.next()
        #expect(setup.signing.budgets == [SigningBudget.proposed(for: .seconds(5))])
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

    @Test func `a stream ends when its task is cancelled, and its subscriber is forgotten`() async {
        let setup = Setup()
        let task = Task { [provider = setup.provider] in
            var count = 0
            let events: AsyncStream<ConnectionEvent> = provider.events()
            for await _ in events {
                count += 1
            }
            return count
        }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await setup.provider.subscriberCount == 1)
        task.cancel()
        // The opening's marker, and nothing after: no look ran.
        #expect(await task.value == 1)
        var forgotten = false
        for _ in 0 ..< 1000 where !forgotten {
            forgotten = await setup.provider.subscriberCount == 0
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(forgotten)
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
        for _ in 0 ..< 2 {
            guard let event = await connectionIterator.next() else { break }
            connectionAudit.check(event)
            connectionEvents.append(event.summary)
        }
        for _ in 0 ..< 2 {
            guard let event = await processIterator.next() else { break }
            processAudit.check(event)
            processEvents.append(event.summary)
        }
        #expect(connectionEvents == ["resynchronized", "appeared 10", "ended 10"])
        #expect(processEvents == ["resynchronized", "appeared 40", "exited 40"])
        #expect(connectionAudit.violations.isEmpty && connectionAudit.finish() == nil)
        #expect(processAudit.violations.isEmpty && processAudit.finish() == nil)
        #expect(await setup.provider.looksCompleted == 7)
    }
}
