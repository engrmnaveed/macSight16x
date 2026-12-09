// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the network source reads the system with. The app uses the system's own readers; tests put in their own.
struct NetworkReaders: Sendable {
    /// Every interface's counters, or `nil` when the interface MIB is not there.
    var counters: @Sendable () -> [NetworkInterfaceCounters]?

    /// System Configuration's kind for each port it lists, by name, or unknown when its answer is no use or could
    /// not be had. Can take milliseconds, so the source never waits for it during a read. It answers a cancelled
    /// request at once, which is how the source gives up a request that never returns.
    var kinds: @Sendable () async -> Observed<[ObservedString: NetworkInterfaceKind]>

    /// Every interface's addresses, or `nil` when the system did not answer.
    var addresses: @Sendable () -> [ObservedString: NetworkAddressReader.Addresses]?

    /// The path monitor's latest answer, or `nil` before its first.
    var path: @Sendable () -> NetworkPathState?

    /// Hands a run's requests to what watches the network path, so that a change of the path asks for a read and for
    /// the facts. Called with every run's requests; between runs a change asks nothing.
    var connectEvents: @Sendable (SourceRequests) -> Void

    /// The system's own readers, with a path monitor that runs as long as the readers are kept.
    static func system() -> NetworkReaders {
        system(watching: NetworkPathWatcher())
    }

    /// The system's own readers, which give the path from `watcher` and hand it every run's requests: what
    /// `system()` makes, with a watcher a test can reach.
    static func system(watching watcher: NetworkPathWatcher) -> NetworkReaders {
        NetworkReaders(
            counters: NetworkCounterReader.read,
            kinds: NetworkKindReader.read,
            addresses: NetworkAddressReader.read,
            path: { watcher.latest },
            connectEvents: { watcher.requests.connect($0) }
        )
    }
}
