// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
import Synchronization

/// A listener the test opens on 127.0.0.1 that accepts every connection, holds it for a set time, then closes it:
/// what a child the test starts connects to. Nothing leaves this Mac, and nothing is read from a connection.
final class HoldingListener: Sendable {
    let port: UInt16
    private let descriptor: Int32
    private let hold: Duration
    private let state = Mutex((stopped: false, accepted: 0))
    private let queue = DispatchQueue(label: "listener")

    init(hold: Duration) throws {
        (descriptor, port) = try Loopback.listener()
        self.hold = hold
        let flags = fcntl(descriptor, F_GETFL, 0)
        _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
        queue.async { [self] in
            serve()
        }
    }

    /// How many connections it has accepted.
    var accepted: Int {
        state.withLock(\.accepted)
    }

    /// Stops accepting and closes the listener.
    func stop() {
        state.withLock { $0.stopped = true }
        queue.sync {}
        close(descriptor)
    }

    /// Accepts until stopped, waking every 20 ms to see whether it was.
    private func serve() {
        while !state.withLock(\.stopped) {
            var watched = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&watched, 1, 20) > 0 else { continue }
            let connection = accept(descriptor, nil, nil)
            guard connection >= 0 else { continue }
            state.withLock { $0.accepted += 1 }
            let milliseconds = Int(hold / .milliseconds(1))
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(milliseconds)) {
                close(connection)
            }
        }
    }
}
