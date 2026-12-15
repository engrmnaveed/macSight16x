// SPDX-License-Identifier: Apache-2.0

import Dispatch
@testable import S1Shared
import Synchronization
import Testing

/// The wake that starts the background reader: a real Dispatch source, on a queue of the test's own.
struct ReaderWakeTests {
    @Test func `a wake returns at once, the reader runs later on its queue, and wakes before it runs merge`() throws {
        let queue = DispatchQueue(label: "s1.test.reader")
        let key = DispatchSpecificKey<Int>()
        queue.setSpecific(key: key, value: 1)
        let seen = WakeTrace()
        let wake = ReaderWake(queue: queue)
        wake.start {
            seen.onQueue.withLock { $0 = $0 && DispatchQueue.getSpecific(key: key) == 1 }
            seen.runs.withLock { $0 += 1 }
        }
        // Hold the reader's queue with a block that waits for `gate`, which this test holds: the reader cannot run.
        let held: Bool = seen.gate.withLock { _ in
            queue.async {
                seen.started.withLock { $0 = true }
                seen.gate.withLock { _ in }
            }
            var tries = 0
            while !seen.started.withLock({ $0 }), tries < 50_000_000 {
                tries += 1
            }
            guard seen.started.withLock({ $0 }) else {
                return false
            }
            for _ in 0 ..< 3 {
                wake.wake()
            }
            return seen.runs.withLock { $0 } == 0
        }
        try #require(held, "the queue was never held, or the reader ran while it was")
        // Let go: the reader runs once, for the three wakes, after the held block.
        var flushes = 0
        while seen.runs.withLock({ $0 }) == 0, flushes < 1000 {
            queue.sync {}
            flushes += 1
        }
        queue.sync {}
        #expect(seen.runs.withLock { $0 } == 1)
        #expect(seen.onQueue.withLock { $0 })
        // A wake after a run makes it run again.
        wake.wake()
        flushes = 0
        while seen.runs.withLock({ $0 }) == 1, flushes < 1000 {
            queue.sync {}
            flushes += 1
        }
        #expect(seen.runs.withLock { $0 } == 2)
    }
}

/// What the wake test's blocks share: a gate the test holds, whether the held block started, and the reader's runs.
private final class WakeTrace: Sendable {
    let gate = Mutex(0)
    let started = Mutex(false)
    let runs = Mutex(0)
    let onQueue = Mutex(true)
}
