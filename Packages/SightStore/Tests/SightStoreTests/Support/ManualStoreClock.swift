// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightStore
import Synchronization

/// A store clock moved by hand. Both clocks move together unless a test sets the wall clock on its own.
final class ManualStoreClock: StoreClock {
    private let reading: Mutex<ClockReading>

    init(wall: Date, monotonic: TimeInterval = 1000) {
        reading = Mutex(ClockReading(wall: wall, monotonic: monotonic))
    }

    func now() -> ClockReading {
        reading.withLock { $0 }
    }

    var wall: Date {
        now().wall
    }

    /// Moves both clocks on.
    func advance(by seconds: TimeInterval) {
        reading.withLock {
            $0 = ClockReading(wall: $0.wall.addingTimeInterval(seconds), monotonic: $0.monotonic + seconds)
        }
    }

    /// Sets the wall clock alone, as a person or the network would.
    func setWall(_ wall: Date) {
        reading.withLock { $0 = ClockReading(wall: wall, monotonic: $0.monotonic) }
    }

    /// Starts the monotonic clock again, as a restart of the Mac does.
    func restartMonotonic(at monotonic: TimeInterval = 50) {
        reading.withLock { $0 = ClockReading(wall: $0.wall, monotonic: monotonic) }
    }
}
