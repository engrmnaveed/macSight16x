// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightStore
import Synchronization

/// Simulated time, which each run of the writer starts from what the database has recorded, so the store's start rule
/// takes it. The monotonic clock moves with it.
final class WriterClock: StoreClock {
    /// 2026-12-04 00:00:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_796_342_400)
    private static let bootOffset: TimeInterval = 1_700_000_000

    private let wall = Mutex(WriterClock.start)

    func now() -> ClockReading {
        let wall = wall.withLock { $0 }
        return ClockReading(wall: wall, monotonic: wall.timeIntervalSince1970 - Self.bootOffset)
    }

    func set(wall date: Date) {
        wall.withLock { $0 = date }
    }

    func advance(by seconds: TimeInterval) {
        wall.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}
