// SPDX-License-Identifier: Apache-2.0

import Foundation

/// When the store next looks for what browsers' programs left under other actors and in agents' sessions (store.md
/// §15.8): once in a UTC day, and after one that failed again and again, each time after a longer wait. It is kept in
/// memory only: a start clears by the list first, which looks for the same.
///
/// It is no step of the day's deletions. Were it one, a clearing that cannot succeed would hold those back, and what
/// goes by its age is then the last thing that bounds how long a far end stays.
struct FlowClearingSchedule {
    /// How long after the first failure it is tried again. The wait doubles with each.
    static let firstWait: TimeInterval = 10 * 60
    static let longestWait: TimeInterval = 60 * 60

    /// The day it was last done.
    private var done: Int64?

    /// When it last failed, and how often in a row.
    private var failed: Date?
    private var failures = 0

    /// Whether it is to be made at a time. Where store time was set back, nothing says how long ago a failure was.
    func isDue(at time: Date) -> Bool {
        guard let today = FlowRetentionDay.day(of: time.stored) else { return false }
        guard let failed else { return done != today }
        return time < failed || time >= failed.addingTimeInterval(Self.wait(after: failures))
    }

    /// Notes that it was done at a time.
    mutating func done(at time: Date) {
        self = Self(done: FlowRetentionDay.day(of: time.stored))
    }

    /// Notes that it failed at a time.
    mutating func failed(at time: Date) {
        failed = time
        failures += 1
    }

    private static func wait(after failures: Int) -> TimeInterval {
        min(firstWait * pow(2, Double(failures - 1)), longestWait)
    }
}
