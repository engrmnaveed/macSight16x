// SPDX-License-Identifier: Apache-2.0

/// The system calls the live socket reader makes, each returning plain values or why it could not read.
///
/// The live calls (`libproc`'s descriptor list and socket details) are in `SightSamplingLive`; the rules that make
/// one reading of a process's sockets from them are pure (`SocketRead`), so they are tested on scripted calls. The
/// calls give the record's fields as the system reports them, sorted into plain cases, and the rules decide whether
/// the record checks out.
package protocol SocketCalls: Sendable {
    /// The descriptors of the process on `pid` that are sockets, of every family, as far as a list of at most `limit`
    /// descriptors of any kind reaches, and whether the list holds every descriptor the process has.
    func socketDescriptors(of pid: Int32, limit: Int) -> Result<DescriptorList, ReadFailure>

    /// What the socket on descriptor `descriptor` of the process on `pid` is now: `closed` when the descriptor no
    /// longer holds a socket; `gone` when no process holds the pid.
    func socket(of pid: Int32, descriptor: Int32) -> Result<SocketLookup, ReadFailure>
}

/// The socket descriptors one list found, and whether the list holds every descriptor the process has.
package struct DescriptorList: Sendable, Hashable {
    /// The socket descriptors, in the order listed.
    package var sockets: [Int32]

    /// False when the list stopped at its limit: the process may hold more sockets.
    package var isComplete: Bool

    package init(sockets: [Int32], isComplete: Bool) {
        self.sockets = sockets
        self.isComplete = isComplete
    }
}

/// What one descriptor held when it was read.
package enum SocketLookup: Sendable, Hashable {
    /// A socket, with its record as the system gave it, at exactly the record's size.
    case socket(SocketRecord)
    /// Nothing that is a socket any more: the descriptor was closed, or now holds something else.
    case closed
}

/// The system's record of one socket, with each field sorted into plain cases and the addresses kept as bytes.
package struct SocketRecord: Sendable, Hashable {
    /// The address family the socket was made with.
    package enum Family: Sendable, Hashable {
        case ipv4
        case ipv6
        /// Any other family (a local socket, a routing socket): not an Internet socket.
        case other
    }

    /// Which detail the record carries.
    package enum Detail: Sendable, Hashable {
        /// A TCP connection's details, with its state.
        case tcp(TCPState)
        /// An Internet socket's details with no TCP state: UDP and the rest.
        case internet
        /// Neither.
        case other
    }

    /// Where a TCP socket is in its life.
    package enum TCPState: Sendable, Hashable {
        case closed
        case listening
        /// Any state from the first attempt to connect to the last before closed.
        case open
        /// A state the system's header does not name.
        case unrecognized
    }

    /// The protocol number, sorted.
    package enum TransportProtocol: Sendable, Hashable {
        case tcp
        case udp
        case other
    }

    package var family: Family
    package var detail: Detail
    package var transport: TransportProtocol

    /// Whether the system says the socket's addresses are IPv4, IPv6, or both (`insi_vflag`). An IPv6 socket that
    /// speaks IPv4 says IPv4, and its addresses are then IPv4 addresses.
    package var saysIPv4: Bool
    package var saysIPv6: Bool

    /// The local and remote addresses as the system's sixteen bytes: an IPv6 address, or twelve bytes and then an IPv4
    /// address.
    package var localBytes: [UInt8]
    package var remoteBytes: [UInt8]

    /// The ports, in this Mac's own byte order.
    package var localPort: UInt16
    package var remotePort: UInt16

    /// The system's handle for the socket. In memory only, and it prints as a placeholder (`SocketHandle`).
    package var handle: SocketHandle

    package init(
        family: Family,
        detail: Detail,
        transport: TransportProtocol,
        saysIPv4: Bool,
        saysIPv6: Bool,
        localBytes: [UInt8],
        remoteBytes: [UInt8],
        localPort: UInt16,
        remotePort: UInt16,
        handle: SocketHandle
    ) {
        self.family = family
        self.detail = detail
        self.transport = transport
        self.saysIPv4 = saysIPv4
        self.saysIPv6 = saysIPv6
        self.localBytes = localBytes
        self.remoteBytes = remoteBytes
        self.localPort = localPort
        self.remotePort = remotePort
        self.handle = handle
    }
}
