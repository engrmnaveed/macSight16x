// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The clock a sampling provider stamps its streams with: the wall-clock time read once when the provider started,
/// plus the time elapsed since on the continuous clock.
///
/// It never reads the wall clock again, so a wall clock set back or forward while the provider runs does not move a
/// stream's times, and they never go back (architecture §16.2). Both seams of one provider share one.
public struct StreamTime: Sendable, Hashable {
    /// The wall-clock time when the provider started.
    public let base: Date

    /// The continuous clock's time when the provider started.
    public let origin: Duration

    /// Makes a stream clock from the wall-clock time and the continuous clock's time at the same start.
    public init(base: Date, origin: Duration) {
        self.base = base
        self.origin = origin
    }

    /// Makes a stream clock by reading the clock's two times once, now.
    public init(reading clock: some SamplingClock) {
        self.init(base: clock.wallTime(), origin: clock.continuousTime())
    }

    /// The time elapsed since the start at a continuous-clock time. A time before the start is the start.
    public func elapsed(at continuous: Duration) -> Duration {
        max(.zero, continuous - origin)
    }

    /// The stream moment `elapsed` after the start.
    public func moment(afterElapsed elapsed: Duration) -> Date {
        base.addingTimeInterval(max(.zero, elapsed).seconds)
    }

    /// The stream moment at a continuous-clock time: the start's wall-clock time plus the time elapsed since.
    public func moment(at continuous: Duration) -> Date {
        moment(afterElapsed: elapsed(at: continuous))
    }
}

extension Duration {
    /// The duration in seconds.
    var seconds: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    /// The duration in whole nanoseconds, rounded down, pinned to what an `Int64` holds.
    var nanoseconds: Int64 {
        let parts = components
        let scaled = parts.seconds.multipliedReportingOverflow(by: 1_000_000_000)
        let total = scaled.partialValue.addingReportingOverflow(parts.attoseconds / 1_000_000_000)
        guard !scaled.overflow, !total.overflow else {
            return parts.seconds < 0 ? .min : .max
        }
        return total.partialValue
    }
}
