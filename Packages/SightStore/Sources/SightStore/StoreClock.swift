// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The two clocks the store goes by at one instant.
public struct ClockReading: Sendable, Equatable {
    /// The date on the Mac's clock, which a person or the network can set.
    public let wall: Date

    /// Seconds on a clock that only counts forward and keeps counting while the Mac sleeps. Store time follows it
    /// within a run of the app (store.md §7).
    public let monotonic: TimeInterval

    /// Makes a reading.
    public init(wall: Date, monotonic: TimeInterval) {
        self.wall = wall
        self.monotonic = monotonic
    }
}

/// Where the store reads the time. The app uses `SystemStoreClock`; tests move a clock by hand.
public protocol StoreClock: Sendable {
    /// Both clocks, now.
    func now() -> ClockReading
}

/// The Mac's clock, and `CLOCK_MONOTONIC_RAW`. clock_gettime(3) documents it as unaffected by frequency or time
/// adjustments and, unlike `CLOCK_UPTIME_RAW`, as counting while the Mac sleeps.
public struct SystemStoreClock: StoreClock {
    /// Makes the system clock.
    public init() {}

    /// Both clocks, now.
    public func now() -> ClockReading {
        ClockReading(wall: Date.now, monotonic: Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9)
    }
}
