// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Synchronization
import Testing

/// An erase that comes while the store is at work. What was worked out before the rows were deleted is not written
/// after it, or some of them would be back once the erase had said that it is done (store.md §6).
@Suite(.timeLimit(.minutes(5)))
struct ErasePullTests {
    /// The pull asks the sampler for its readings, and the erase comes before it has them all.
    @Test(arguments: [1.0, 40])
    func `a pull under way brings nothing back`(minutes: Double) async throws {
        let fixture = try await StoreFixture()
        let (isReading, mayGoOn) = (AsyncStream<Void>.makeStream(), DispatchSemaphore(value: 0))
        let isHeld = Mutex(false)
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(5)) { index, time in
            let holds = isHeld.withLock { isHeld in
                defer { isHeld = false }
                return isHeld
            }
            if holds {
                isReading.continuation.finish()
                _ = mayGoOn.wait(timeout: .now() + 60)
            }
            return .known(Double(index) + time)
        }
        try await fixture.simulate(provider, for: 7200)
        #expect(try await fixture.count("metric_1m_recent") > 0)

        fixture.clock.advance(by: minutes * 60)
        isHeld.withLock { $0 = true }
        let pull = Task { try await fixture.store.pull(from: provider) }
        for await _ in isReading.stream {}
        #expect(try await fixture.store.eraseAll() == .erased)
        mayGoOn.signal()
        try await pull.value
        for table in ["metric_1m_recent", "metric_1m", "metric_series", "metric_gap"] {
            #expect(try await fixture.count(table) == 0, "\(table)")
        }

        try await fixture.simulate(provider, for: 600)
        #expect(try await fixture.count("metric_1m_recent") == 5 * 10, "it records again, and only from then on")
    }

    /// A job reads how far the store got, and the erase comes before it writes how far it got itself.
    @Test func `a job under way does not put back how far the store had got`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(5))
        try await fixture.simulate(provider, for: 7200)
        let before = try await fixture.store.loadedProgress()
        var next = before
        next.movedThrough = before.pulledThrough
        try await fixture.store.eraseAll()
        let erased = try await fixture.progress()

        let ran = Mutex(false)
        let isDone = try await fixture.store.transaction("seal", from: before, to: next) { _ in
            ran.withLock { $0 = true }
        }
        let didRun = ran.withLock { $0 }
        #expect(!isDone && !didRun)
        #expect(try await fixture.progress() == erased)

        // One that was written just before the erase, and hears of it only after.
        let standing = try await fixture.store.loadedProgress()
        #expect(await !fixture.store.reached(next, from: before))
        #expect(try await fixture.store.loadedProgress() == standing)

        try await fixture.simulate(provider, for: 600)
        #expect(try await fixture.count("metric_1m_recent") == 5 * 10, "the next pull goes on from the erase")
    }

    /// The app pulls ten seconds into each minute, and each pull but the first looks back a minute for late readings.
    /// An erase comes before the pull of its own minute or after it, with the wall clock where it always was, or set
    /// two hours away from store time.
    @Test(arguments: [5.0, 30], [0.0, 7200, -7200])
    func `the pulls after an erase bring back no minute from before it`(second: Double, set: Double) async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(5)) { _, time in
            .known(time)
        }
        fixture.clock.advance(by: 10)
        try await fixture.pull(20, from: provider)
        fixture.clock.setWall(fixture.clock.wall.addingTimeInterval(set))
        try await fixture.pull(40, from: provider)
        let erased = try #require(try await fixture.progress().pulledThrough) + 60
        fixture.clock.advance(by: second - 10)
        #expect(try await fixture.store.eraseAll() == .erased)
        #expect(try await fixture.count("metric_1m_recent") == 0)
        #expect(try await fixture.progress().pulledThrough == erased)

        fixture.clock.advance(by: second < 10 ? 10 - second : 70 - second)
        try await fixture.pull(3, from: provider)
        #expect(try await fixture.dump("metric_1m_recent", where: "start < \(erased)").isEmpty)
        #expect(try await fixture.count("metric_1m_recent") == 5 * (second < 10 ? 2 : 3), "it records again")
        // Of the minute it came in, only the readings since: from second 10 on, or from second 30 on.
        let since = second < 10 ? 5 : 3
        let whole = "start = \(erased) AND readings = \(since)"
        #expect(try await fixture.dump("metric_1m_recent", where: whole).count == 5)
    }

    /// The sampler hands over the gaps of its last hour at every pull, whatever the store took before.
    @Test func `the first pull after an erase brings back no gap from before it`() async throws {
        let fixture = try await StoreFixture()
        let source = TestSource.cpu
        let rule = SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(10))
        await fixture.provider.setCapabilities(source.capabilities(rule), of: source.id)
        for (start, end) in [(0.0, 1200.0), (1800, 3000)] {
            let points = StoreFixture.points(from: start, to: end, every: 10)
            await fixture.provider.record(source.metric, of: source.id, points)
        }
        let gap = ObservationGap(from: StoreFixture.at(1200), to: StoreFixture.at(1800), reason: .fellBehind)
        try await fixture.provider.record(#require(gap), of: source.id)
        fixture.clock.advance(by: 2400)
        try await fixture.store.pull(from: fixture.provider)
        #expect(try await fixture.count("metric_gap") == 1)

        #expect(try await fixture.store.eraseAll() == .erased)
        #expect(try await fixture.count("metric_gap") == 0)
        fixture.clock.advance(by: 120)
        try await fixture.store.pull(from: fixture.provider)
        #expect(try await fixture.dump("metric_gap").isEmpty)
        #expect(try await fixture.count("metric_1m_recent") == 2, "it records again")
    }

    /// The app pulls from one place. Were it to pull from two, the store could take the other pull's write for an
    /// erase, begin afresh, and write nothing for a quarter of an hour.
    @Test func `a pull does nothing while another is under way`() async throws {
        let fixture = try await StoreFixture()
        let (isReading, mayGoOn) = (AsyncStream<Void>.makeStream(), DispatchSemaphore(value: 0))
        let reads = Mutex(0)
        let isHeld = Mutex(false)
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(1)) { _, time in
            reads.withLock { $0 += 1 }
            let holds = isHeld.withLock { isHeld in
                defer { isHeld = false }
                return isHeld
            }
            if holds {
                isReading.continuation.finish()
                _ = mayGoOn.wait(timeout: .now() + 60)
            }
            return .known(time)
        }
        try await fixture.simulate(provider, for: 600, pullEvery: 60)
        fixture.clock.advance(by: 60)
        isHeld.withLock { $0 = true }
        let pull = Task { try await fixture.store.pull(from: provider) }
        for await _ in isReading.stream {}

        let before = reads.withLock { $0 }
        try await fixture.store.pull(from: provider)
        let after = reads.withLock { $0 }
        #expect(after == before, "it asks the sampler for nothing")
        #expect(try await fixture.count("metric_1m_recent") == 10)
        mayGoOn.signal()
        try await pull.value
        #expect(try await fixture.count("metric_1m_recent") == 11)

        try await fixture.simulate(provider, for: 120, pullEvery: 60)
        #expect(try await fixture.count("metric_1m_recent") == 13, "the next ones go on")
    }

    /// The app has one store of the vitals. Were there another, the first would find out at its next write.
    @Test func `a store that did not do the erase itself goes on from it too`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(5))
        try await fixture.simulate(provider, for: 7200)
        fixture.clock.advance(by: 600)
        try await MetricsStore(database: fixture.store.database, clock: fixture.clock).eraseAll()
        let erased = try #require(try await fixture.progress().pulledThrough)

        try await fixture.store.pull(from: provider)
        #expect(try await fixture.count("metric_1m_recent") == 0)
        try await fixture.simulate(provider, for: 3000)
        #expect(try await fixture.count("metric_1m_recent") == 5 * 50)
        #expect(try await fixture.dump("metric_1m_recent", where: "start < \(erased)").isEmpty)
    }
}

extension StoreFixture {
    /// Pulls some times, with a minute after each, into its own store or into another over the same database.
    func pull(_ times: Int, from provider: any VitalsProvider, into other: MetricsStore? = nil) async throws {
        for _ in 0 ..< times {
            try await (other ?? store).pull(from: provider)
            clock.advance(by: 60)
        }
    }

    /// How far the store got, as it is stored.
    func progress() async throws -> StoreProgress {
        try await store.database.pool.read(StoreProgress.load)
    }
}
