// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Synchronization
import Testing

/// The loop that pulls once a minute, and what the app has it do after each pull (store.md §7). No test waits for a
/// minute: the wait between two pulls is the test's.
@Suite(.timeLimit(.minutes(25)))
struct PullLoopTests {
    /// Reads another clock, and cancels the task that reads it, as a quit in the middle of a pull would.
    private struct QuittingClock: StoreClock {
        let clock: ManualStoreClock

        func now() -> ClockReading {
            withUnsafeCurrentTask { $0?.cancel() }
            return clock.now()
        }
    }

    /// Runs the loop until it has waited `turns` times, and gives what happened in order. Each wait moves the clock on
    /// by as long as the loop asked for.
    private static func run(_ fixture: StoreFixture, turns: Int) async -> [String] {
        let events = Mutex<[String]>([])
        let loop = Task {
            await fixture.store.run(reading: fixture.provider, limitsOn: HandClock()) {
                let time = try? await fixture.store.loadedProgress().clock.lastStoreTime
                events.withLock { $0.append("work after \(time.map(Self.minute) ?? "nothing")") }
                await Task.yield()
                events.withLock { $0.append("work over") }
            } waiting: { seconds in
                let waits = events.withLock { events in
                    events.append("wait")
                    return events.count { $0 == "wait" }
                }
                fixture.clock.advance(by: seconds)
                if waits == turns {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }
        await loop.value
        return events.withLock(\.self)
    }

    /// The minute of the day of a stored time.
    private static func minute(_ time: Double) -> String {
        "minute \(Int((time - StoreFixture.midnight.timeIntervalSince1970) / 60))"
    }

    @Test func `the work comes after each pull, and the next pull after the work`() async throws {
        let fixture = try await StoreFixture()
        #expect(await Self.run(fixture, turns: 3) == [
            "work after minute 0", "work over", "wait",
            "work after minute 1", "work over", "wait",
            "work after minute 2", "work over", "wait",
        ])
    }

    /// What else is done once a minute does not hang on the vitals.
    @Test func `the work comes after a pull that failed too`() async throws {
        let fixture = try await StoreFixture()
        await fixture.store.close()
        #expect(await Self.run(fixture, turns: 2) == [
            "work after nothing", "work over", "wait", "work after nothing", "work over", "wait",
        ])
    }

    /// The app ends the loop as it quits. The pull under way comes to its end, and nothing is begun after it.
    @Test func `a loop that is ended in the middle of a pull does no more work`() async throws {
        let fixture = try await StoreFixture()
        let store = MetricsStore(database: fixture.store.database, clock: QuittingClock(clock: fixture.clock))
        let events = Mutex<[String]>([])
        let loop = Task {
            await store.run(reading: fixture.provider, limitsOn: HandClock()) {
                events.withLock { $0.append("work") }
            } waiting: { _ in
                events.withLock { $0.append("wait") }
            }
        }
        await loop.value
        #expect(events.withLock(\.self).isEmpty)
    }
}
