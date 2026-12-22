// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
import Synchronization

/// A listener the test opens on 127.0.0.1 that accepts every connection, holds it for a set time, or until the test
/// lets go, then closes it: what a child the test starts connects to. Nothing leaves this Mac, and nothing is read
/// from a connection.
final class HoldingListener: Sendable {
    private struct State {
        var stopped = false
        var accepted = 0
        /// The connections held until the test lets go.
        var held: [Int32] = []
    }

    let port: UInt16
    private let descriptor: Int32
    private let hold: Duration?
    private let state = Mutex(State())
    private let queue = DispatchQueue(label: "listener")

    /// Listens, and holds each connection for `hold`, or until `letGo()` when there is none.
    init(hold: Duration?) throws {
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

    /// Closes the connections held until now without a set time.
    func letGo() {
        let held = state.withLock { state in
            defer { state.held = [] }
            return state.held
        }
        held.forEach { close($0) }
    }

    /// Stops accepting, closes the listener, and lets go of every connection still held without a set time.
    func stop() {
        state.withLock { $0.stopped = true }
        queue.sync {}
        close(descriptor)
        letGo()
    }

    /// Accepts until stopped, waking every 20 ms to see whether it was.
    private func serve() {
        while !state.withLock(\.stopped) {
            var watched = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&watched, 1, 20) > 0 else { continue }
            let connection = accept(descriptor, nil, nil)
            guard connection >= 0 else { continue }
            state.withLock { state in
                state.accepted += 1
                if hold == nil {
                    state.held.append(connection)
                }
            }
            guard let hold else { continue }
            let milliseconds = Int(hold / .milliseconds(1))
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(milliseconds)) {
                close(connection)
            }
        }
    }
}
