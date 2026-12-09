// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Synchronization

/// A read that blocks its thread until the test lets it go. Nothing here waits on a clock: a caller that did not
/// return when it should would hang, and the time limit turns that into a failure.
final class StuckRead: Sendable {
    private let started = DispatchSemaphore(value: 0)
    private let gate = DispatchSemaphore(value: 0)
    private let runs = Mutex(0)

    /// How many times the read has begun.
    var begun: Int {
        runs.withLock { $0 }
    }

    /// The read: says it began, then waits to be let go.
    func block() {
        runs.withLock { $0 += 1 }
        started.signal()
        gate.wait()
    }

    /// Returns once the read has begun, without holding a thread of the cooperative pool.
    func untilStarted() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                self.started.wait()
                continuation.resume()
            }
        }
    }

    /// Lets the read finish.
    func release() {
        gate.signal()
    }
}
