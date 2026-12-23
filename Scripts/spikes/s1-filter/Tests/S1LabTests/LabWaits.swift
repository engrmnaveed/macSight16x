// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Lab
@testable import S1Shared

/// How the lab's tests wait. The lab starts a client on a thread of its own at once, and its server from a task, which
/// waits for a thread of Swift's shared pool: on a machine with few cores the other tests can hold them all for many
/// seconds. So a test waits for what it checks, and its limits are only for a run that hangs.
enum LabWaits {
    /// The most a wait may take before the test counts as hung.
    static let ceilingNs: UInt64 = 300 * Nanoseconds.second
    /// The same for one round trip. A server that never answers uses it up once in each of the four series, one after
    /// the other, which still ends inside the suite's ten minutes.
    static let roundCeilingNs: UInt64 = 120 * Nanoseconds.second

    /// Waits until the server on `port` has taken every connection made before this call, and says whether it has. It
    /// makes one more and waits for the server to close it: a listener gives its connections in the order they came,
    /// so by then the server has had the earlier ones. The server counts this one too.
    static func serverHasTakenAll(on port: UInt16) -> Bool {
        let deadline = uptimeNanoseconds() + ceilingNs
        let last = LoopbackSocket.connect(.ipv4, .tcp, port: port, untilNs: deadline)
        guard last >= 0 else {
            return false
        }
        defer { close(last) }
        guard LoopbackSocket.send(last, count: 1, untilNs: deadline) == 1 else {
            return false
        }
        return LoopbackSocket.receiving(last, count: 1, untilNs: deadline).ending == .closedByPeer
    }
}
