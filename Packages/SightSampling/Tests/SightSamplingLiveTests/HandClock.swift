// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling
import Synchronization

/// A sampling clock the test moves by hand, for a live test whose processes take their own time: the provider's looks
/// and rounds come due only when the test moves it, however long a busy Mac takes to run a child.
final class HandClock: SamplingClock {
    private let now = Mutex(Duration.zero)

    func wallTime() -> Date {
        Date()
    }

    func continuousTime() -> Duration {
        now.withLock { $0 }
    }

    /// Returns once the test has moved the clock to `deadline`, looking every millisecond.
    func sleep(until deadline: Duration, tolerance _: Duration) async throws {
        while continuousTime() < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Moves the clock on.
    func advance(by step: Duration) {
        now.withLock { $0 += step }
    }
}
