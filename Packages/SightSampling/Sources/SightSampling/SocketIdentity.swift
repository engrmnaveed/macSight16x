// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What makes one connected socket the same socket from one look to the next: the system's handle, the transport and
/// both endpoints. A connection is one process's holding of one such socket.
///
/// A socket that several processes hold, as after a fork, is one connection: reported under the holder that already
/// reports it, or else under the holder that started first. When that holder lets go while another still holds the
/// socket, the connection continues under the other, the one that started first, with its record unchanged: its
/// `process` stays the process that opened or accepted it, as first reported, and its first sighting stays.
public struct SocketIdentity: Sendable, Hashable {
    /// The system's handle for the socket. In memory only.
    public var handle: SocketHandle

    /// The protocol it runs over.
    public var transport: Transport

    /// Its end on this Mac.
    public var local: Endpoint

    /// The other end.
    public var remote: Endpoint

    /// Makes a socket's identity.
    public init(handle: SocketHandle, transport: Transport, local: Endpoint, remote: Endpoint) {
        self.handle = handle
        self.transport = transport
        self.local = local
        self.remote = remote
    }

    /// The identity of a socket a look read, or `nil` if it is not connected.
    public init?(_ socket: SocketReading) {
        guard case let .connected(remote) = socket.state else { return nil }
        self.init(handle: socket.handle, transport: socket.transport, local: socket.local, remote: remote)
    }
}

/// A connection the provider has seen but not reported, because its stream held the open-record limit.
public struct WaitingConnection: Sendable, Hashable {
    /// The process holding it.
    public var process: ProcessKey

    /// The socket.
    public var socket: SocketIdentity

    /// Which side opened it, as inferred when it was first seen. It does not change.
    public var direction: Direction

    /// When the provider first saw it.
    public var firstSeen: Date

    /// When the provider last saw it open.
    public var lastSeen: Date

    /// Makes a waiting connection.
    public init(process: ProcessKey, socket: SocketIdentity, direction: Direction, firstSeen: Date, lastSeen: Date) {
        self.process = process
        self.socket = socket
        self.direction = direction
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
    }
}

/// One process's holding of one socket: what a connection record stands for.
struct ConnectionKey: Sendable, Hashable {
    var process: ProcessKey
    var socket: SocketIdentity
}

extension SocketIdentity {
    /// A fixed order of sockets, so that the provider's choices do not depend on the order a reader listed them in.
    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        let left = (lhs.transport.rawValue, lhs.local.order, lhs.remote.order, lhs.handle.value)
        let right = (rhs.transport.rawValue, rhs.local.order, rhs.remote.order, rhs.handle.value)
        if left.0 != right.0 {
            return left.0 < right.0
        }
        if left.1 != right.1 {
            return left.1.lexicographicallyPrecedes(right.1)
        }
        if left.2 != right.2 {
            return left.2.lexicographicallyPrecedes(right.2)
        }
        return left.3 < right.3
    }
}

private extension Endpoint {
    /// The endpoint as bytes to order by: the family, the address and the port.
    var order: [UInt8] {
        [address.family == .ipv4 ? 4 : 6] + address.octets + [UInt8(port >> 8), UInt8(port & 0xFF)]
    }
}
