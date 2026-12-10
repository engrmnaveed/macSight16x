// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The seam behind which the sampling provider tells time.
///
/// Its own small protocol, so the package needs nothing of the vitals sampler. The live clock (`ContinuousClock` and
/// the wall clock) comes with the provider that runs looks; tests drive a manual one. A provider reads the wall clock
/// once, when it starts (`StreamTime`), and from then on only the continuous clock.
public protocol SamplingClock: Sendable {
    /// The wall-clock time now. Read once, when the provider starts.
    func wallTime() -> Date

    /// The time now on a monotonic clock that keeps counting while the Mac sleeps, from a fixed point of its own.
    func continuousTime() -> Duration

    /// Waits until the continuous clock reaches `deadline`, or up to `tolerance` after it. Throws if the waiting task
    /// is cancelled.
    func sleep(until deadline: Duration, tolerance: Duration) async throws
}
