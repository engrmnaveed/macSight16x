// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// The `SourceRequests` of the run in progress, kept where a notification handler can reach them without waiting.
///
/// A source keeps one beside each watcher it owns, hands it every run's requests in `connect(_:)`, and lets the
/// watcher's handler call it. A call takes the requests under a lock and makes one call on them: it reads nothing,
/// logs nothing and allocates nothing that grows. Before the first run, and once a run has ended, it does nothing.
/// A handler makes one call for each event: one whose event may change both a read and the facts asks for both in
/// one call, which leaves one note, so the sampler never takes the read without the facts.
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

    /// Asks for a read at the next whole second and says the facts may have changed, in one note that the sampler
    /// takes whole: for an event that may change what a read sees and what only the facts see, such as an address.
    func readSoonWithFacts() {
        current.withLock { $0 }?.readSoonWithFacts()
    }
}
