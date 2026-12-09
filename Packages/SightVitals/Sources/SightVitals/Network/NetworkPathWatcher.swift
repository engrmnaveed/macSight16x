// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Network
import SightCore
import Synchronization

/// Keeps the latest answer of the Network framework's path monitor, so a read can return it at once, and asks the
/// sampler for a read and for the facts whenever the path changes.
///
/// The monitor reports by callback, on a queue of its own, "with the current path when start is called and any time
/// the path changes" (`Network/path_monitor.h`). It observes the system's own view of the path and sends no traffic.
/// It runs from when the watcher is made until the watcher goes away, with its source. Each answer asks for a read at
/// the next whole second, which sees the interfaces and the connectivity, and for the facts, which see addresses
/// that no read sees (docs/engineering/vitals/network.md §2). A handler only stores the path's state and calls the
/// run's requests (`WatcherRequests`).
final class NetworkPathWatcher: Sendable {
    /// The monitor's latest answer, where its handler and the reads can both reach it.
    final class Latest: Sendable {
        private let state: Mutex<NetworkPathState?>

        init(_ state: NetworkPathState? = nil) {
            self.state = Mutex(state)
        }

        /// The latest answer, or `nil` before the first, or when its status is one this code does not know.
        var current: NetworkPathState? {
            state.withLock { $0 }
        }

        func record(_ new: NetworkPathState?) {
            state.withLock { $0 = new }
        }
    }

    private let monitor = NWPathMonitor()
    private let latestPath = Latest()
    /// The run's requests, which every answer of the monitor asks through.
    let requests = WatcherRequests()

    /// Starts the monitor.
    init() {
        let latest = latestPath
        let requests = requests
        // The handler holds what it writes to, not the watcher, which cancels the monitor when it goes.
        monitor.pathUpdateHandler = { path in
            Self.handle(NetworkPathState(path), latest: latest, requests: requests)
        }
        monitor.start(queue: DispatchQueue(label: "\(SightProduct.bundleIdentifierPrefix).vitals.network-path"))
    }

    deinit {
        monitor.cancel()
    }

    /// The monitor's latest answer, or `nil` before its first one, or when its status is one this code does not know.
    var latest: NetworkPathState? {
        latestPath.current
    }

    /// What the handler does with each answer of the monitor: it stores the path's state, asks for a read at the
    /// next whole second, and says the facts may have changed, and nothing more. Of the path it keeps only the status
    /// and two flags; its interfaces and gateways are never read.
    static func handle(_ state: NetworkPathState?, latest: Latest, requests: WatcherRequests) {
        latest.record(state)
        requests.readSoon()
        requests.factsChanged()
    }
}
