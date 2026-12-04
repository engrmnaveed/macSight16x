// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightStore
import Synchronization

/// Simulated time. The monotonic clock stays a fixed distance behind the wall clock, so every run of the writer looks
/// like the same boot and the store's clock guard trusts the time.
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
