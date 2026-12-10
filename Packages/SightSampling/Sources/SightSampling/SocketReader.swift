// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The seam behind which the sampling provider reads the sockets a process holds.
///
/// The live reader is `LiveSocketReader` (`libproc`'s descriptor list and socket details, for the person's own
/// processes); tests use scripted readers. A reader never logs what it read, and keeps the system's socket handle in
/// memory only.
public protocol SocketReader: Sendable {
    /// Every Internet socket this very process holds now, reading at most `limit` sockets of any family, or why none
    /// could be read: `gone` when the process exited or its pid went to another process. A process with more sockets
    /// than `limit`, or more descriptors than the reader lists, reads as stopped at the cap.
    func readSockets(of process: ProcessKey, limit: Int) -> SocketsRead
}

/// What a reader read of one process's sockets, and how many socket records it read to get there, of every family:
/// what the provider's cap on sockets for a look counts.
public struct SocketsRead: Sendable, Hashable {
    /// The process's Internet sockets, as far as the reader got, or why none could be used.
    public var reading: SocketsReading

    /// How many socket records the reader read.
    public var socketsRead: Int

    /// How many of them did not check out and were passed over.
    public var unclassified: Int

    /// Makes what one read gave.
    public init(reading: SocketsReading, socketsRead: Int, unclassified: Int = 0) {
        self.reading = reading
        self.socketsRead = socketsRead
        self.unclassified = unclassified
    }
}
