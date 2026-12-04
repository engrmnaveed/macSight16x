// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// Counts how often a read ran.
final class RunCount: Sendable {
    private let runs = Mutex(0)

    var value: Int {
        runs.withLock { $0 }
    }

    func add() {
        runs.withLock { $0 += 1 }
    }
}
