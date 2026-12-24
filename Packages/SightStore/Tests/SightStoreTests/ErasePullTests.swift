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
    /// How far the store got, as it is stored.
    func progress() async throws -> StoreProgress {
        try await store.database.pool.read(StoreProgress.load)
    }
}
