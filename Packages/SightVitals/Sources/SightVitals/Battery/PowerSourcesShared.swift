// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// The newest read of the power sources, kept so that callers who asked at the same moment share one read.
///
/// The battery and power sources are due on the same wakeup, and each needs the whole snapshot. A caller notes how
/// many reads had started when it asked. When its turn on the reader comes, a read that started after that is at
/// least as new as its own would have been asked for, so it takes that read's result and makes no call. A read that
/// started before the caller asked is never handed to it, so nobody gets a snapshot older than their request.
final class PowerSourcesShared: Sendable {
    private struct State {
        /// How many reads have started.
        var started = 0
        /// The newest finished read: its number, and what it returned (`nil` when the system gave no information).
        var newest: (number: Int, snapshot: PowerSourcesSnapshot?)?
    }

    private let state = Mutex(State())

    /// How many reads have started. A caller takes this when it asks.
    var readsStarted: Int {
        state.withLock { $0.started }
    }

    /// The result of a read that started after `asked` reads had, if there is one; otherwise the result of `read`,
    /// made now. Called on the reader's queue only, so one at a time.
    func snapshot(askedAfter asked: Int, read: () -> PowerSourcesSnapshot?) -> PowerSourcesSnapshot? {
        let (shared, number) = state.withLock { state -> (PowerSourcesSnapshot??, Int) in
            if let newest = state.newest, newest.number > asked {
                return (.some(newest.snapshot), newest.number)
            }
            state.started += 1
            return (nil, state.started)
        }
        if let shared {
            return shared
        }
        let snapshot = read()
        state.withLock { $0.newest = (number, snapshot) }
        return snapshot
    }
}
