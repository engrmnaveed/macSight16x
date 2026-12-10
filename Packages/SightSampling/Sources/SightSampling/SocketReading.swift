// SPDX-License-Identifier: Apache-2.0

import SightNet

/// The system's own handle for one socket, which tells two sockets with the same endpoints apart.
///
/// Kept in memory only, to identify a socket from one look to the next: never stored, sent or logged. Printed,
/// printed for debugging, dumped or reflected, it shows a placeholder and nothing of its value, alone or inside
/// another value.
public struct SocketHandle: Sendable, Hashable, Comparable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable
{
    let value: UInt64

    /// Wraps the handle the system reported.
    public init(_ value: UInt64) {
        self.value = value
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.value < rhs.value
    }

    /// A fixed placeholder. The handle is never printed.
    public var description: String {
        "<socket handle>"
    }

    /// The same placeholder.
    public var debugDescription: String {
        description
    }

    /// A reflection with no children, so a dump or a mirror shows nothing of the value.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}

/// What a socket is doing, as far as the sampling provider needs to know.
public enum SocketState: Sendable, Hashable {
    /// Waiting for connections on its local endpoint.
    case listening
    /// Joined to another end: a TCP socket in any state from the first attempt to before it is closed, or a UDP
    /// socket with a fixed peer. Only these are connections.
    case connected(remote: Endpoint)
    /// Anything else: an unconnected UDP socket, a closed one.
    case other
}

/// One Internet socket a process holds, as one look read it.
public struct SocketReading: Sendable, Hashable {
    /// The system's handle for it.
    public var handle: SocketHandle

    /// The protocol it runs over.
    public var transport: Transport

    /// Its end on this Mac.
    public var local: Endpoint

    /// What it is doing.
    public var state: SocketState

    /// Whether it is an IPv6 socket that the system says speaks IPv4 too (both versions in `insi_vflag`): a listener
    /// that does accepts IPv4 connections as well as IPv6 ones.
    public var isDualStack: Bool

    /// Makes a reading of one socket.
    public init(
        handle: SocketHandle,
        transport: Transport,
        local: Endpoint,
        state: SocketState,
        isDualStack: Bool = false
    ) {
        self.handle = handle
        self.transport = transport
        self.local = local
        self.state = state
        self.isDualStack = isDualStack
    }
}

/// What one look read of the sockets of one process.
public enum SocketsReading: Sendable, Hashable {
    /// Every socket the process holds.
    case complete([SocketReading])
    /// Those the reader read before it stopped at its cap: the process holds more.
    case stoppedAtCap([SocketReading])
    /// None, and why: refused, gone (the process exited before its sockets were read), or not supported. A reader
    /// refused even one of a process's sockets reports the whole process as refused: a look uses nothing of a process
    /// it could read only in part.
    case failed(ReadFailure)
    /// The look stopped, at its cap, before it read this process.
    case notRead
}
