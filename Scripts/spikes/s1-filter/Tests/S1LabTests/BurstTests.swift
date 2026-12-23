// SPDX-License-Identifier: Apache-2.0

@testable import S1Lab
@testable import S1Shared
import Synchronization
import Testing

/// A clock that only moves when the lab waits on it, so that pacing is checked with no real waiting.
final class FakeClock: LabClock {
    private let now: Mutex<UInt64>
    /// Every deadline the lab waited for, in order.
    private let waits = Mutex<[UInt64]>([])

    init(startNs: UInt64 = 1_000_000_000) {
        now = Mutex(startNs)
    }

    var deadlines: [UInt64] {
        waits.withLock { $0 }
    }

    func nowNs() -> UInt64 {
        now.withLock { $0 }
    }

    func sleep(untilNs deadline: UInt64) {
        waits.withLock { $0.append(deadline) }
        now.withLock { $0 = max($0, deadline) }
    }

    func advance(byNs step: UInt64) {
        now.withLock { $0 += step }
    }
}

/// A connector that ends each connection at once, as a table says, taking time on the fake clock; or never.
final class FakeConnector: Burst.Connector {
    private let started = Mutex(0)
    let outcome: @Sendable (Int) -> (ConnectOutcome, UInt64)?

    init(_ outcome: @escaping @Sendable (Int) -> (ConnectOutcome, UInt64)?) {
        self.outcome = outcome
    }

    var count: Int {
        started.withLock { $0 }
    }

    func start(timeoutNs _: UInt64, done: @escaping @Sendable (ConnectOutcome, UInt64) -> Void) {
        let index = started.withLock { count in
            defer { count += 1 }
            return count
        }
        if let (ending, elapsedNs) = outcome(index) {
            done(ending, elapsedNs)
        }
    }
}

struct BurstTests {
    @Test func `the pacer spaces events evenly and puts each in its second`() {
        let pacer = Pacer(startNs: 100, perSecond: 4)
        #expect(pacer.intervalNs == 250_000_000)
        #expect((0 ..< 9).map(pacer.dueNs) == (0 ..< 9).map { 100 + UInt64($0) * 250_000_000 })
        #expect((0 ..< 9).map(pacer.second) == [0, 0, 0, 0, 1, 1, 1, 1, 2])
    }

    @Test func `a rate is bytes over time, and nothing over no time`() {
        #expect(Rate.perSecond(1000, elapsedNs: Nanoseconds.second) == 1000)
        #expect(Rate.perSecond(8 << 20, elapsedNs: Nanoseconds.second / 2) == 16 << 20)
        #expect(Rate.perSecond(5, elapsedNs: 0) == 0)
        #expect(Rate.perSecond(UInt64.max, elapsedNs: 1) == UInt64.max)
    }

    @Test func `a burst starts each connection when it is due, and counts them by second`() {
        let clock = FakeClock()
        let plan = Burst.Plan(target: .loopback, perSecond: 5, seconds: 3, timeoutNs: Nanoseconds.second)
        // Every third fails, every fifth times out, the rest are ready in (index + 1) milliseconds.
        let connector = FakeConnector { index in
            if index % 5 == 4 {
                return (.timedOut, Nanoseconds.second)
            }
            return (index % 3 == 2 ? .failed : .ready, UInt64(index + 1) * Nanoseconds.millisecond)
        }
        let begun = clock.nowNs()
        let record = Burst.run(plan, connector: connector, clock: clock)
        #expect(connector.count == 15)
        #expect(record.planned == 15 && record.started == 15 && record.notStarted == 0 && record.unfinished == 0)
        #expect(record.timedOut == 3)
        #expect(record.failed == 4)
        #expect(record.succeeded == 8)
        #expect(record.bySecond.map(\.started) == [5, 5, 5])
        #expect(record.bySecond.map(\.largestNs) == [Nanoseconds.second, Nanoseconds.second, Nanoseconds.second])
        #expect(record.latency.count == 8)
        #expect(record.latency.maxNs == 14 * Nanoseconds.millisecond)
        #expect(record.ratePerSecond == 5 && record.seconds == 3 && record.timeoutMs == 1000)
        // Paced at 200 ms from a start 10 ms ahead, and nothing waited on beyond the plan.
        let due = (0 ..< 15).map { begun + Burst.settleStepNs + UInt64($0) * 200 * Nanoseconds.millisecond }
        #expect(Array(clock.deadlines.prefix(15)) == due)
        #expect(clock.deadlines.count == 15)
    }

    @Test func `connections that never end stop new ones at the limit, and the burst still ends`() {
        let clock = FakeClock()
        let plan = Burst.Plan(target: .remote, perSecond: 100, seconds: 3, timeoutNs: Nanoseconds.second)
        let record = Burst.run(plan, connector: FakeConnector { _ in nil }, clock: clock)
        #expect(record.started == Burst.inFlightLimit)
        #expect(record.notStarted == 300 - Burst.inFlightLimit)
        #expect(record.unfinished == Burst.inFlightLimit)
        // It waited past the last start by the timeout and a second, in fixed steps, and no longer.
        let lastDue = clock.deadlines[299]
        #expect(clock.nowNs() == lastDue + 10 * Nanoseconds.millisecond + plan.timeoutNs + Nanoseconds.second)
    }

    @Test func `the plans are fixed, and a burst's length is held to its range`() {
        let loopback = Burst.Plan.make(remote: false, seconds: 1000)
        #expect(loopback.perSecond == 50 && loopback.seconds == Burst.maximumSeconds && loopback.target == .loopback)
        let remote = Burst.Plan.make(remote: true, seconds: 0)
        #expect(remote.perSecond == 2 && remote.seconds == 1 && remote.target == .remote)
        #expect(remote.timeoutNs == 5 * Nanoseconds.second)
    }

    @Test(.timeLimit(.minutes(10)))
    func `a short burst on the loopback interface reaches the lab's own server`() async throws {
        let server = try #require(AcceptingServer(port: 0))
        let bound = uptimeNanoseconds() + LabWaits.ceilingNs
        async let accepted = onThread { server.serve(untilNs: bound) }
        // Whether each connection is made, not how fast: the ceiling is only for one that hangs.
        let plan = Burst.Plan(target: .loopback, perSecond: 20, seconds: 1, timeoutNs: LabWaits.ceilingNs)
        let record = await onThread {
            Burst.run(plan, connector: NetworkConnector.loopback(port: server.port), clock: SystemClock())
        }
        #expect(await onThread { LabWaits.serverHasTakenAll(on: server.port) })
        server.stop()
        #expect(record.succeeded == 20)
        #expect(record.failed == 0 && record.timedOut == 0 && record.unfinished == 0)
        // The burst's, and the one that waited for them.
        #expect(await accepted == 21)
    }
}
