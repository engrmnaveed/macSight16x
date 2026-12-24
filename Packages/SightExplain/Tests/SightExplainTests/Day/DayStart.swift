// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization

/// The start of a day as a test sets it.
final class DayStart: Sendable {
    private let start: Mutex<Date>

    init(_ start: Date) {
        self.start = Mutex(start)
    }

    var latest: Date {
        start.withLock(\.self)
    }

    func set(_ date: Date) {
        start.withLock { $0 = date }
    }

    /// One that is a second later each time it is asked for.
    func next() -> Date {
        start.withLock { start in
            start += 1
            return start
        }
    }
}
