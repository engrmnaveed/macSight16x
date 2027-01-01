// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The time the sampler goes by: a monotonic clock to schedule reads by, and the date to put on what it reads.
///
/// The app uses `ContinuousClock`, which keeps counting while the Mac sleeps. Tests use a clock they move by hand.
public protocol VitalsClock: Clock where Duration == Swift.Duration {
    /// The date on the Mac's clock at an instant of this clock.
    func date(at instant: Instant) -> Date
}

/// Monotonic time that stops during sleep.
protocol SleepTracking: Sendable {
    var uptime: Duration { get }
}

extension ContinuousClock: VitalsClock, SleepTracking {
    var uptime: Duration {
        .nanoseconds(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
    }

    /// The date on the Mac's clock at an instant, counted back from now.
    public func date(at instant: Instant) -> Date {
        Date.now.addingTimeInterval(-instant.duration(to: now).timeInterval)
    }
}
