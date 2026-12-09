// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Synchronization

/// A read that blocks its thread until the test lets it go. Nothing here waits on a clock. A wait gives up when the
/// test's task is cancelled, as when its time limit is reached, so a read that never begins fails the test instead
/// of keeping the test process from ever ending.
final class StuckRead: Sendable {
    private struct Runs {
        /// How many times the read has begun.
        var begun = 0
        /// How many of those `untilStarted` has returned for.
        var seen = 0
    }

    private let gate = DispatchSemaphore(value: 0)
    private let runs = Mutex(Runs())

    /// How many times the read has begun.
    var begun: Int {
        runs.withLock { $0.begun }
    }

    /// The read: says it began, then waits to be let go.
    func block() {
        runs.withLock { $0.begun += 1 }
        gate.wait()
    }

    /// Returns once the read has begun one more time than this has returned for, without holding a thread of the
    /// cooperative pool, or once the test is cancelled.
    func untilStarted() async {
        while !Task.isCancelled {
            let started = runs.withLock { runs in
                guard runs.begun > runs.seen else { return false }
                runs.seen += 1
                return true
            }
            if started {
                return
            }
            await Task.yield()
        }
    }

    /// Lets the read finish.
    func release() {
        gate.signal()
    }
}
