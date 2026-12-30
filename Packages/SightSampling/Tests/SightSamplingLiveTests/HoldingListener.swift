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
        /// How long each connection held for a set time was held in fact, by the port at its other end.
        var times: [UInt16: Duration] = [:]
    }

    let port: UInt16
    private let descriptor: Int32
    private let hold: Duration?
    private let notesTimes: Bool
    private let state = Mutex(State())
    private let queue = DispatchQueue(label: "listener")

    /// Listens, and holds each connection for `hold`, or until `letGo()` when there is none. With `notesTimes` it keeps
    /// how long it held each for a set time (`times`); without, it keeps nothing of a connection it has closed, so that
    /// a test that counts the bytes held does not count these.
    init(hold: Duration?, notesTimes: Bool = false) throws {
        (descriptor, port) = try Loopback.listener()
        self.hold = hold
        self.notesTimes = notesTimes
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

    /// With `notesTimes`, how long it held each connection that it closed after a set time, by the port at the
    /// connection's other end: no less than was asked, and more where the timer was late.
    var times: [UInt16: Duration] {
        state.withLock(\.times)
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
            let began = ContinuousClock.now
            let port = notesTimes ? Loopback.remotePort(of: connection) : nil
            state.withLock { state in
                state.accepted += 1
                if hold == nil {
                    state.held.append(connection)
                }
            }
            guard let hold else { continue }
            let milliseconds = Int(hold / .milliseconds(1))
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { [self] in
                let held = ContinuousClock.now - began
                close(connection)
                if let port {
                    state.withLock { $0.times[port] = held }
                }
            }
        }
    }
}
