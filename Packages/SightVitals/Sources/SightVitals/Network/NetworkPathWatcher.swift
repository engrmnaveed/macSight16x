// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Network
import SightCore
import Synchronization

/// Keeps the latest answer of the Network framework's path monitor, so a read can return it at once.
///
/// The monitor reports by callback, on a queue of its own, whenever the path changes. It observes the system's own
/// view of the path and sends no traffic. It runs from when the watcher is made until the watcher goes away.
final class NetworkPathWatcher: Sendable {
    private let monitor = NWPathMonitor()
    private let state = Mutex<NetworkPathState?>(nil)

    /// Starts the monitor.
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.record(path)
        }
        monitor.start(queue: DispatchQueue(label: "\(SightProduct.bundleIdentifierPrefix).vitals.network-path"))
    }

    deinit {
        monitor.cancel()
    }

    /// The monitor's latest answer, or `nil` before its first one, or when its status is one this code does not know.
    var latest: NetworkPathState? {
        state.withLock { $0 }
    }

    private func record(_ path: NWPath) {
        let new = NetworkPathState(path)
        state.withLock { $0 = new }
    }
}
