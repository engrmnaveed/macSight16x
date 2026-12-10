// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling

/// The sampling provider's clock on this Mac: the wall clock, read once when the provider starts, and the continuous
/// clock, which keeps counting while the Mac sleeps (`ContinuousClock`), from the moment this clock was made.
public struct LiveSamplingClock: SamplingClock {
    private let origin: ContinuousClock.Instant

    /// Makes a clock whose continuous time starts now.
    public init() {
        origin = ContinuousClock.now
    }

    public func wallTime() -> Date {
        Date()
    }

    public func continuousTime() -> Duration {
        origin.duration(to: ContinuousClock.now)
    }

    /// Sleeps on the continuous clock until `deadline`, at once if it has passed: the deadline is an instant, never a
    /// count of nanoseconds built from a duration that could be negative.
    public func sleep(until deadline: Duration, tolerance: Duration) async throws {
        try await ContinuousClock().sleep(until: origin.advanced(by: max(.zero, deadline)), tolerance: tolerance)
    }
}
