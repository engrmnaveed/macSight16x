// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Synchronization
import Testing

/// The stream of updates: a read arrives only once the clock reaches it, and none is built for a subscriber that has
/// stopped listening.
struct DemoVitalsUpdatesTests {
    @Test func `a read is not delivered before the clock reaches it`() async {
        let (provider, clock) = Hour.provider(at: Day.at(10, 1))
        let stream = await provider.updates()
        let limit = Day.at(10, 1, 30)
        clock.advance(to: limit)
        clock.finish()
        let samples = await collect(stream).compactMap(\.sample)

        #expect(samples.allSatisfy { $0.time <= limit })
        // Every read from 10:01:01 to 10:01:30, which is 59 to 30 seconds before now.
        var expected = 0
        for interval in Hour.intervals.values {
            expected += (30 ... 59).count { $0 % interval == 0 }
        }
        #expect(samples.count == expected)
        #expect(samples.first?.time == Day.at(10, 1, 1))
        #expect(samples.last?.time == limit)
    }

    @Test func `a subscriber that stops listening is not fed again when the clock moves on`() async {
        let tally = Tally()
        let clock = DemoClock(start: Day.at(10, 1, 55))
        let provider = DemoVitalsProvider(vitals: Self.countedHour(tally), clock: clock)
        let (stream, feeder) = provider.makeUpdates()
        let (arrivals, arrived) = AsyncStream.makeStream(of: Void.self)
        let listener = Task {
            for await _ in stream {
                arrived.yield(())
            }
        }
        // The read at 10:01:56 reaches the listener, which then stops. The four reads that follow are not built.
        clock.advance(to: Day.at(10, 1, 56))
        var arrivalsSoFar = arrivals.makeAsyncIterator()
        _ = await arrivalsSoFar.next()
        listener.cancel()
        await listener.value
        clock.advance(to: Day.now)
        clock.finish()
        await feeder.value
        #expect(tally.reads == 1)
    }

    @Test func `a feed that is cancelled builds nothing even if the clock has passed every read`() async {
        let tally = Tally()
        let clock = DemoClock(start: Day.at(10, 1, 55))
        let vitals = Self.countedHour(tally)
        let provider = DemoVitalsProvider(vitals: vitals, clock: clock)
        let reads = vitals.reads(after: clock.now)
        clock.advance(to: Day.now)
        let (stream, continuation) = AsyncStream.makeStream(of: VitalsUpdate.self)
        let stopped = DemoClock(start: Day.now)
        let feeder = Task {
            // Held here until it is cancelled, so it starts feeding already cancelled.
            _ = await stopped.wait(until: .distantFuture)
            await provider.feed(reads, into: continuation)
        }
        feeder.cancel()
        await feeder.value
        #expect(tally.reads == 0)
        #expect(await collect(stream).isEmpty)
    }

    /// An hour of one source, read every second, that counts each read made of it.
    static func countedHour(_ tally: Tally) -> DemoVitals {
        let source = DemoSourceVitals(
            id: "cpu",
            capabilities: SourceCapabilities(coverage: [CPUMetric.usage: .exact]),
            facts: nil,
            series: [DemoSeries(CPUMetric.usage) { _ in
                tally.add()
                return 0.5
            }]
        )
        return DemoVitals(sources: [source], now: Day.now)
    }
}

/// A count that a test and the code it tests can both add to.
final class Tally: Sendable {
    private let total = Mutex(0)

    /// How many times `add` has been called.
    var reads: Int {
        total.withLock { $0 }
    }

    func add() {
        total.withLock { $0 += 1 }
    }
}
