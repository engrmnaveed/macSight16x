// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Synchronization

/// A TCP server on 127.0.0.1 that takes connections, reads what each sends within a short time, and closes it, until it
/// is told to stop or its deadline comes. Used by `burst` on the loopback interface and by `spawn`.
final class AcceptingServer: Sendable {
    /// How long the server reads from one connection before it closes it.
    static let readTimeoutNs: UInt64 = 200 * Nanoseconds.millisecond

    let port: UInt16
    private let listener: Int32
    private let stopped = Mutex(false)

    /// Binds to `port` (0 for one the system picks); nil when it cannot.
    init?(port: UInt16) {
        guard let bound = LoopbackSocket.bound(.ipv4, .tcp, port: port) else {
            return nil
        }
        listener = bound.descriptor
        self.port = bound.port
    }

    /// Takes connections until `stop()` or `deadline`, then closes the listener. Gives how many it took.
    func serve(untilNs deadline: UInt64) -> Int {
        var accepted = 0
        while !stopped.withLock({ $0 }), uptimeNanoseconds() < deadline {
            let slice = min(
                deadline,
                uptimeNanoseconds() + UInt64(LoopbackSocket.pollSliceMs) * Nanoseconds.millisecond
            )
            let connection = LoopbackSocket.accept(listener, untilNs: slice)
            guard connection >= 0 else {
                continue
            }
            accepted += 1
            _ = LoopbackSocket.receive(connection, count: 1, untilNs: uptimeNanoseconds() + Self.readTimeoutNs)
            close(connection)
        }
        close(listener)
        return accepted
    }

    func stop() {
        stopped.withLock { $0 = true }
    }
}
