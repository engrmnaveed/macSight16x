// SPDX-License-Identifier: Apache-2.0

import Foundation

/// When the flow store's jobs are next due, by store time. It is kept in memory only: after a start they are due at
/// once.
struct FlowJobSchedule {
    /// How long after the roll-ups were last made up to date they are made again.
    static let rollUpInterval: TimeInterval = 15 * 60

    /// How long the jobs wait after one failed, as on a full disk.
    static let retryInterval: TimeInterval = 10 * 60

    /// Whether a run is going on. A call that comes meanwhile does nothing.
    var isRunning = false

    private var rolledUp: Date?
    private var failed: Date?

    /// Whether the roll-ups are to be made at a time.
    func isRollUpDue(at time: Date) -> Bool {
        !isRunning && Self.hasPassed(Self.retryInterval, since: failed, at: time)
            && Self.hasPassed(Self.rollUpInterval, since: rolledUp, at: time)
    }

    /// Notes that the roll-ups were up to date at a time.
    mutating func rolledUp(at time: Date) {
        rolledUp = time
    }

    /// Notes that a job failed at a time.
    mutating func failed(at time: Date) {
        failed = time
    }

    /// Whether an interval has passed. Store time may be set back, and then nothing says how much did: the work, which
    /// is safe to do again, is due.
    private static func hasPassed(_ interval: TimeInterval, since start: Date?, at time: Date) -> Bool {
        guard let start else { return true }
        return time < start || time >= start.addingTimeInterval(interval)
    }
}
