// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightSampling

/// The socket reader's system calls on this Mac, through documented interfaces only, needing no privilege, for the
/// person's own processes (other accounts' are refused):
/// - `proc_pidinfo` with `PROC_PIDLISTFDS` (`struct proc_fdinfo`, sized in bytes), and `proc_pidfdinfo` with
///   `PROC_PIDFDSOCKETINFO` (`struct socket_fdinfo`, `struct in_sockinfo`, `struct tcp_sockinfo`), declared in
///   `<libproc.h>` and `<sys/proc_info.h>`.
///
/// A record is taken only when the call returns exactly its size. The descriptor list is sized from the system's own
/// estimate in bytes, with room to spare, and read again with twice the room if it fills what it was given, since a
/// process can open descriptors between the two calls; a list that fills the room its limit allows is cut, never
/// whole. The socket's handle (`soi_so`) is passed on in memory only. Nothing is logged.
struct LiveSocketCalls: SocketCalls {
    /// Room for this many descriptors beyond the system's estimate.
    static let headroom = 32

    func socketDescriptors(of pid: Int32, limit: Int) -> Result<DescriptorList, ReadFailure> {
        Self.descriptors(limit: limit) { buffer in
            errno = 0
            // The call writes into `buffer`, at most its byte count, and returns how many bytes it wrote, or zero with
            // `errno` set; given no buffer, it says about how many bytes the list takes.
            let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(clamping: buffer.count))
            return bytes > 0 || errno == 0 ? .success(Int(bytes)) : .failure(LiveProcessCalls.failure(errno))
        }
    }

    /// The socket descriptors from `list`, a call that writes `struct proc_fdinfo` records into the bytes it is given
    /// and says how many bytes it wrote, or, given no bytes, about how many the list takes. The room is that estimate
    /// and `headroom` more, at most `limit` records; a list that fills its room is read once more with twice the room,
    /// and one that fills that too, or the room `limit` allows, is given as cut: a list that fills its room is never
    /// whole.
    static func descriptors(
        limit: Int,
        list: (UnsafeMutableRawBufferPointer) -> Result<Int, ReadFailure>
    ) -> Result<DescriptorList, ReadFailure> {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let limit = max(1, limit)
        let estimate: Int
        switch list(UnsafeMutableRawBufferPointer(start: nil, count: 0)) {
        case let .success(bytes): estimate = bytes
        case let .failure(failure): return .failure(failure)
        }
        var capacity = min(max(0, estimate) / stride + headroom, limit)
        for attempt in 0 ..< 2 {
            var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
            let bytes: Int
            // The call writes into the array's own storage, at most its byte count.
            switch descriptors.withUnsafeMutableBytes({ list($0) }) {
            case let .success(written): bytes = written
            case let .failure(failure): return .failure(failure)
            }
            let count = min(max(0, bytes) / stride, capacity)
            let isFull = count == capacity
            if !isFull || capacity == limit || attempt == 1 {
                let sockets = descriptors.prefix(count).filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) }
                return .success(DescriptorList(sockets: sockets.map(\.proc_fd), isComplete: !isFull))
            }
            capacity = min(capacity * 2, limit)
        }
        return .failure(.notSupported)
    }

    func socket(of pid: Int32, descriptor: Int32) -> Result<SocketLookup, ReadFailure> {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        errno = 0
        // The call writes into `info`'s own storage, at most its size, and returns how many bytes it wrote.
        let filled = proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, size)
        if filled == size {
            return .success(.socket(Self.record(of: info.psi)))
        }
        guard filled <= 0 else { return .failure(.notSupported) }
        switch errno {
        // The descriptor was closed, or holds something other than a socket now.
        case EBADF, ENOTSOCK: return .success(.closed)
        default: return .failure(LiveProcessCalls.failure(errno))
        }
    }

    /// The record's fields, sorted into plain cases, with the addresses as the sixteen bytes the system wrote.
    static func record(of socket: socket_info) -> SocketRecord {
        let family: SocketRecord.Family = switch socket.soi_family {
        case AF_INET: .ipv4
        case AF_INET6: .ipv6
        default: .other
        }
        let internet: in_sockinfo
        let detail: SocketRecord.Detail
        switch socket.soi_kind {
        case Int32(SOCKINFO_TCP):
            internet = socket.soi_proto.pri_tcp.tcpsi_ini
            detail = .tcp(tcpState(socket.soi_proto.pri_tcp.tcpsi_state))
        case Int32(SOCKINFO_IN):
            internet = socket.soi_proto.pri_in
            detail = .internet
        default:
            internet = in_sockinfo()
            detail = .other
        }
        let transport: SocketRecord.TransportProtocol = switch socket.soi_protocol {
        case IPPROTO_TCP: .tcp
        case IPPROTO_UDP: .udp
        default: .other
        }
        return SocketRecord(
            family: family,
            detail: detail,
            transport: transport,
            saysIPv4: internet.insi_vflag & UInt8(INI_IPV4) != 0,
            saysIPv6: internet.insi_vflag & UInt8(INI_IPV6) != 0,
            localBytes: bytes(of: internet.insi_laddr),
            remoteBytes: bytes(of: internet.insi_faddr),
            localPort: port(internet.insi_lport),
            remotePort: port(internet.insi_fport),
            handle: SocketHandle(socket.soi_so)
        )
    }

    /// A TCP state of `<sys/proc_info.h>` (`TSI_S_*`).
    static func tcpState(_ state: Int32) -> SocketRecord.TCPState {
        switch state {
        case TSI_S_CLOSED: .closed
        case TSI_S_LISTEN: .listening
        case TSI_S_SYN_SENT ... TSI_S_TIME_WAIT: .open
        default: .unrecognized
        }
    }

    /// The bytes of an address field, which is sixteen bytes: an IPv6 address, or twelve bytes then an IPv4 address.
    /// The read stays inside the field.
    static func bytes(of field: some Any) -> [UInt8] {
        withUnsafeBytes(of: field) { Array($0) }
    }

    /// A port as the system keeps it, in network byte order in the low sixteen bits, in this Mac's own order.
    static func port(_ value: Int32) -> UInt16 {
        UInt16(bigEndian: UInt16(truncatingIfNeeded: value))
    }
}
