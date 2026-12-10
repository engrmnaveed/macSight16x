// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightSampling

/// The sampling provider's socket reader on this Mac: every Internet socket one of the person's processes holds, with
/// the system's handle, the transport, both ends and the state (architecture §16.9).
///
/// The rules are `SocketRead`'s: the descriptor list is capped, a record that does not come back at its exact size
/// makes the process not supported for the look, the state is decided before the version, a record that does not
/// check out is passed over and counted, and the sockets belong to the process only if it still holds its pid once they
/// are read. The handle is kept in memory only, and nothing is logged.
public struct LiveSocketReader: SocketReader {
    let read: SocketRead<LiveSocketCalls, LiveProcessCalls>

    /// Makes a reader.
    public init() {
        read = SocketRead(
            calls: LiveSocketCalls(),
            process: ProcessRead(calls: LiveProcessCalls(), personUserID: LiveProcessReader.currentUserID)
        )
    }

    public func readSockets(of process: ProcessKey, limit: Int) -> SocketsRead {
        read.sockets(of: process, limit: limit)
    }
}
