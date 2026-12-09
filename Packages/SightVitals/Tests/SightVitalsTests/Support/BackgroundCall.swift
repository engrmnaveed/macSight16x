// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// A call run in a task of its own, so the test can go on while it waits, and see whether it has returned. Waiting
/// for it gives up when the test is cancelled, as when its time limit is reached, so a call that never returns
/// fails the test instead of keeping the test process from ever ending.
final class BackgroundCall: Sendable {
    private let returned = Mutex(false)

    /// Starts `body` in a task of its own.
    init(_ body: @escaping @Sendable () async -> Void) {
        Task {
            await body()
            self.returned.withLock { $0 = true }
        }
    }

    /// Whether the call has returned.
    var hasReturned: Bool {
        returned.withLock { $0 }
    }

    /// Returns once the call has returned, or once the test is cancelled.
    func wait() async {
        while !Task.isCancelled, !hasReturned {
            await Task.yield()
        }
    }
}
