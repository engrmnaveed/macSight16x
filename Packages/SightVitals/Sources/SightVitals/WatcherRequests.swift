// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// The `SourceRequests` of the run in progress, kept where a notification handler can reach them without waiting.
///
/// A source keeps one beside each watcher it owns, hands it every run's requests in `connect(_:)`, and lets the
/// watcher's handler call it. A call takes the requests under a lock and makes one call on them: it reads nothing,
/// logs nothing and allocates nothing that grows. Before the first run, and once a run has ended, it does nothing.
/// A handler may make more than one call for an event, such as a read and a facts read; each is under the bounds of
/// `SourceRequests`.
final class WatcherRequests: Sendable {
    private let current = Mutex<SourceRequests?>(nil)

    /// Keeps the requests of the run that is starting, in place of the last run's.
    func connect(_ requests: SourceRequests) {
        current.withLock { $0 = requests }
    }

    /// Asks for a read at the next whole second.
    func readSoon() {
        current.withLock { $0 }?.readSoon()
    }

    /// Asks for the source's capabilities again.
    func capabilitiesChanged() {
        current.withLock { $0 }?.capabilitiesChanged()
    }

    /// Says that the source's facts may have changed, so the sampler reads them again: for an event that changes
    /// what a read cannot see, such as an address, or that the next read would see only later.
    func factsChanged() {
        current.withLock { $0 }?.factsChanged()
    }
}
