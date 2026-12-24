// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Synchronization
import Testing

/// What is done after each pull is done once a minute whatever the store is at (store.md §5): the loop of the pulls
/// has limits. They, and the wait between two pulls, are on a clock that the test moves.
@Suite(.timeLimit(.minutes(25)))
struct PullLoopLimitTests {
    /// The loop over a store, and how often it has called the work.
    private struct Running {
        let fixture: StoreFixture
        let clock = HandClock()
        let calls: Counted
        let loop: Task<Void, Never>

        /// Begins it, with a source read every ten seconds for an hour, and has it come to its first wait.
        static func begin(_ work: @escaping @Sendable (_ call: Int) async -> Void = { _ in }) async throws -> Running {
            // When a pull is due, so that every wait is a minute.
            let fixture = try await StoreFixture(start: StoreFixture.at(MetricsStore.pullDelay))
            let source = TestSource.cpu
            await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
            await fixture.provider.record(
                source.metric, of: source.id, StoreFixture.points(from: 0, to: 3600, every: 10)
            )
            let running = Running(fixture: fixture, work)
            #expect(await running.waits(afterCall: 1))
            return running
        }

        private init(fixture: StoreFixture, _ work: @escaping @Sendable (_ call: Int) async -> Void) {
            let (clock, calls) = (clock, Counted())
            self.fixture = fixture
            self.calls = calls
            loop = Task {
                await fixture.store.run(reading: fixture.provider, limitsOn: clock) {
                    await work(calls.add())
                } waiting: { seconds in
                    fixture.clock.advance(by: seconds)
                    try await clock.sleep(for: .seconds(seconds))
                }
            }
        }

        /// Whether it comes to waiting for the next minute, with the work called so often by then.
        func waits(afterCall call: Int) async -> Bool {
            await eventually { calls.value == call && clock.waiting == [.seconds(60)] }
        }

        /// Lets a minute pass and the pull and the work after it be done.
        func minute() async {
            let call = calls.value + 1
            clock.advance(by: .seconds(60))
            #expect(await waits(afterCall: call))
        }

        /// The minutes that are stored, counted from the first, with how many readings each has.
        func minutes() async throws -> [Int64: Int] {
            let first = Int64(StoreFixture.midnight.timeIntervalSince1970)
            let rows = try await fixture.store.database.pool.read { connection in
                try Row.fetchAll(connection, sql: "SELECT start, readings FROM metric_1m_recent")
                    .map { (($0["start"] as Int64 - first) / 60, $0["readings"] as Int) }
            }
            return Dictionary(uniqueKeysWithValues: rows)
        }

        func end() async {
            loop.cancel()
            await loop.value
        }
    }

    /// How often something was done.
    final class Counted: Sendable {
        private let count = Mutex(0)

        var value: Int {
            count.withLock(\.self)
        }

        @discardableResult
        func add() -> Int {
            count.withLock { count in
                count += 1
                return count
            }
        }
    }

    /// A clearing, the week's deletion or a rebuild has the database for three minutes. The sampler keeps its hour
    /// meanwhile, so the first pull after them takes all three.
    @Test func `the work is done each minute while something else has the database, and no reading is lost`()
        async throws
    {
        let running = try await Running.begin()
        for _ in 1 ... 20 {
            await running.minute()
        }
        let before = try await running.minutes()
        #expect(before == Dictionary(uniqueKeysWithValues: (0 ..< 20).map { ($0, 6) }))

        let database = running.fixture.store.database
        let hold = Hold()
        let holding = Task { try await database.pool.writeWithoutTransaction { try hold.wait($0) } }
        #expect(await eventually { hold.isInside })
        for _ in 1 ... 3 {
            let call = running.calls.value
            running.clock.advance(by: .seconds(60))
            #expect(await eventually { running.clock.waiting == [MetricsStore.writerWait] }, "the pull waits")
            #expect(running.calls.value == call, "the work waits for the pull")
            running.clock.advance(by: MetricsStore.writerWait)
            #expect(await running.waits(afterCall: call + 1))
        }
        #expect(hold.isInside)
        hold.letGo()
        try await holding.value
        // Every write that was asked for has had its turn once this one has.
        try await database.pool.write { _ in }
        #expect(try await running.minutes() == before, "a pull that was given up writes nothing, not later either")

        await running.minute()
        #expect(try await running.minutes() == Dictionary(uniqueKeysWithValues: (0 ..< 24).map { ($0, 6) }))
        #expect(try await running.fixture.count("metric_1m") == 0)
        #expect(try await running.fixture.count("metric_gap") == 0)
        await running.end()
    }

    /// What a pull writes beside the minutes it takes: only the clocks in the first minutes after a start, and the jobs
    /// that are due.
    enum Write: CaseIterable {
        case clocks, sealing, downsampling, retention
    }

    /// Something else can take the database before any of them.
    @Test(arguments: Write.allCases)
    func `every write of a pull has the pull's limit`(write: Write) async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 600, every: 10))
        fixture.clock.advance(by: 600)
        try await fixture.store.pull(from: fixture.provider)
        // An hour after the day all three jobs are due, in this order.
        let due = StoreFixture.at(25 * 3600)
        let seconds = Int64(due.timeIntervalSince1970)
        let store = write == .clocks ? try await fixture.reopened() : fixture.store
        if [.downsampling, .retention].contains(write) {
            try await store.sealIfDue(at: seconds)
        }
        if write == .retention {
            try await store.downsampleIfDue(at: seconds)
        }

        let (clock, hold) = (HandClock(), Hold())
        let holding = Task { try await store.database.pool.writeWithoutTransaction { try hold.wait($0) } }
        #expect(await eventually { hold.isInside })
        let writing = Task {
            let wait = WriterWait(MetricsStore.writerWait, on: clock)
            if write == .clocks {
                try await store.pull(from: fixture.provider, within: wait)
            } else {
                try await store.runJobs(at: due, within: wait)
            }
        }
        #expect(await eventually { clock.waiting == [MetricsStore.writerWait] })
        clock.advance(by: MetricsStore.writerWait)
        await #expect(throws: StoreError.writeFailed) { try await writing.value }
        #expect(hold.isInside)
        hold.letGo()
        try await holding.value
    }

    /// Something in the work does not come back: the second call's, until the loop is ended. The vitals go on without
    /// it, and so does what is done each minute.
    @Test func `a work that goes on past its limit holds back neither the pulls nor the next minute's work`()
        async throws
    {
        let cancelled = Counted()
        let running = try await Running.begin { call in
            guard call == 2 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
            }
            cancelled.add()
        }
        running.clock.advance(by: .seconds(60))
        #expect(await eventually { running.clock.waiting == [MetricsStore.workWait] })
        #expect(running.calls.value == 2)
        running.clock.advance(by: MetricsStore.workWait)
        #expect(await running.waits(afterCall: 2), "the loop goes on without it")
        for _ in 3 ... 22 {
            await running.minute()
        }
        #expect(running.calls.value == 22)
        #expect(try await running.minutes() == Dictionary(uniqueKeysWithValues: (0 ..< 21).map { ($0, 6) }))
        #expect(cancelled.value == 0, "it is left to go on")
        await running.end()
        #expect(cancelled.value == 1, "a quit cancels it, and waits for it")
    }

    /// The limits leave the next pull its minute: it is due at the earliest half a minute after the loop asks when.
    @Test func `with both limits run out, the next pull is still the next minute's`() {
        let late = MetricsStore.pullDelay + (MetricsStore.writerWait + MetricsStore.workWait).timeInterval
        let next = late + MetricsStore.delayToNextPull(after: StoreFixture.at(late))
        #expect(next == 60 + MetricsStore.pullDelay)
    }

    /// A quit does not wait for what has the database either.
    @Test func `a loop that is ended while its pull waits for the database ends at once`() async throws {
        let running = try await Running.begin()
        let hold = Hold()
        let database = running.fixture.store.database
        let holding = Task { try await database.pool.writeWithoutTransaction { try hold.wait($0) } }
        #expect(await eventually { hold.isInside })
        running.clock.advance(by: .seconds(60))
        #expect(await eventually { running.clock.waiting == [MetricsStore.writerWait] })
        await running.end()
        #expect(hold.isInside)
        #expect(running.calls.value == 1)
        hold.letGo()
        try await holding.value
    }
}
