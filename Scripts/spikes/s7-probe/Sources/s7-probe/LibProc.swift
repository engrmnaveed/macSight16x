// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// Everything in this file uses only <libproc.h> and <sys/proc_info.h>, which ship in the public SDK.

/// Values of `soi_kind` from <sys/proc_info.h> (an anonymous enum there).
enum SocketKind {
    static let generic: Int32 = 0
    static let inet: Int32 = 1
    static let tcp: Int32 = 2
    static let unix: Int32 = 3
    static let kernelEvent: Int32 = 5
    static let kernelControl: Int32 = 6
}

/// Values of `proc_fdtype` from <sys/proc_info.h>.
enum DescriptorType {
    static let vnode: UInt32 = 1
    static let socket: UInt32 = 2
    static let pipe: UInt32 = 6
    static let netPolicy: UInt32 = 9
    static let channel: UInt32 = 10
    static let nexus: UInt32 = 11
}

/// Values of `tcpsi_state` from <sys/proc_info.h>.
enum TCPState {
    static let listen: Int32 = 1
    static let established: Int32 = 4

    static func name(_ state: Int32) -> String {
        switch state {
        case 0: return "closed"
        case 1: return "listen"
        case 2: return "syn-sent"
        case 3: return "syn-received"
        case 4: return "established"
        case 5: return "close-wait"
        case 6: return "fin-wait-1"
        case 7: return "closing"
        case 8: return "last-ack"
        case 9: return "fin-wait-2"
        case 10: return "time-wait"
        default: return "state-\(state)"
        }
    }
}

/// An IPv4 or IPv6 address as raw bytes (4 or 16).
struct IPAddress: Hashable, Sendable {
    let bytes: [UInt8]

    /// Builds an address, turning an IPv4-mapped IPv6 address into plain IPv4.
    init(_ raw: [UInt8]) {
        if raw.count == 16, raw[0..<10].allSatisfy({ $0 == 0 }), raw[10] == 0xFF, raw[11] == 0xFF {
            bytes = Array(raw[12..<16])
        } else {
            bytes = raw
        }
    }

    var isV4: Bool { bytes.count == 4 }
    var isWildcard: Bool { bytes.allSatisfy { $0 == 0 } }

    var isLoopback: Bool {
        if isV4 { return bytes[0] == 127 }
        return bytes.count == 16 && bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
    }

    var isLinkLocal: Bool {
        if isV4 { return bytes[0] == 169 && bytes[1] == 254 }
        return bytes.count == 16 && bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80
    }

    var isPrivate: Bool {
        if isV4 {
            return bytes[0] == 10
                || (bytes[0] == 172 && (bytes[1] & 0xF0) == 16)
                || (bytes[0] == 192 && bytes[1] == 168)
                || (bytes[0] == 100 && (bytes[1] & 0xC0) == 64)
        }
        return bytes.count == 16 && (bytes[0] & 0xFE) == 0xFC
    }

    var isMulticastOrBroadcast: Bool {
        if isV4 { return (bytes[0] & 0xF0) == 224 || bytes.allSatisfy { $0 == 255 } }
        return bytes.count == 16 && bytes[0] == 0xFF
    }

    enum Reach: String, Sendable {
        case wildcard = "any address"
        case loopback = "this Mac only"
        case linkLocal = "link-local"
        case privateRange = "private range"
        case multicast = "multicast or broadcast"
        case publicInternet = "public"
    }

    var reach: Reach {
        if isWildcard { return .wildcard }
        if isLoopback { return .loopback }
        if isLinkLocal { return .linkLocal }
        if isPrivate { return .privateRange }
        if isMulticastOrBroadcast { return .multicast }
        return .publicInternet
    }

    var text: String {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN) + 1)
        let family = isV4 ? AF_INET : AF_INET6
        let result = bytes.withUnsafeBytes { raw in
            inet_ntop(family, raw.baseAddress, &buffer, socklen_t(buffer.count))
        }
        guard result != nil else { return "?" }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

struct Endpoint: Hashable, Sendable {
    let address: IPAddress
    let port: UInt16
}

/// One process, from `proc_pidinfo`.
struct ProcessEntry: Sendable {
    let pid: pid_t
    var parent: pid_t?
    var uid: uid_t?
    /// Untrusted: set by the process itself.
    var name: String = ""
    var startSeconds: UInt64?
    var startMicroseconds: UInt64?
    /// errno of the full `PROC_PIDTBSDINFO` call; 0 when it worked.
    var fullInfoErrno: Int32 = 0
    /// True when the short form (`PROC_PIDT_SHORTBSDINFO`) had to be used.
    var usedShortInfo = false

    var owner: OwnerClass { OwnerClass.of(uid: uid) }
}

/// One Internet socket of a process, from `proc_pidfdinfo`.
struct SocketEntry: Sendable {
    let pid: pid_t
    let descriptor: Int32
    let family: Int32
    let kind: Int32
    let transport: Int32
    /// Only for TCP.
    let tcpState: Int32?
    let hasV4: Bool
    let hasV6: Bool
    let local: Endpoint
    let remote: Endpoint
    /// Bytes waiting in the receive and send buffers right now. Not totals.
    let receiveBuffered: UInt32
    let sendBuffered: UInt32

    var isTCP: Bool { kind == SocketKind.tcp }
    var isListening: Bool { tcpState == TCPState.listen }
    var isConnected: Bool { remote.port != 0 && !remote.address.isWildcard }
    var transportName: String { isTCP ? "tcp" : (transport == IPPROTO_UDP ? "udp" : "ip-\(transport)") }
}

/// What one pass over a process's descriptors found.
struct ProcessSockets: Sendable {
    let pid: pid_t
    /// errno of `PROC_PIDLISTFDS`; 0 when it worked.
    var listErrno: Int32 = 0
    var descriptorCount = 0
    var socketCount = 0
    var unixSocketCount = 0
    /// Descriptors of the user-space networking stack (channel and nexus). Their endpoints are not readable here.
    var channelCount = 0
    var socketInfoFailures = 0
    var sockets: [SocketEntry] = []
}

enum LibProc {
    static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 128)
        let count = pids.withUnsafeMutableBytes { raw in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }.sorted()
    }

    static func entry(_ pid: pid_t) -> ProcessEntry {
        var entry = ProcessEntry(pid: pid)
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        errno = 0
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size {
            entry.parent = pid_t(info.pbi_ppid)
            entry.uid = info.pbi_uid
            let longName = string(fromCArray: info.pbi_name)
            entry.name = longName.isEmpty ? string(fromCArray: info.pbi_comm) : longName
            entry.startSeconds = info.pbi_start_tvsec
            entry.startMicroseconds = info.pbi_start_tvusec
            return entry
        }
        entry.fullInfoErrno = errno == 0 ? EINVAL : errno
        var short = proc_bsdshortinfo()
        let shortSize = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        if proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, shortSize) == shortSize {
            entry.usedShortInfo = true
            entry.parent = pid_t(short.pbsi_ppid)
            entry.uid = short.pbsi_uid
            entry.name = string(fromCArray: short.pbsi_comm)
        }
        return entry
    }

    static func path(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Start time in seconds from `sysctl` (`KERN_PROC_PID`, documented in sysctl(3)). Works across owners.
    static func startSecondsFromSysctl(_ pid: pid_t) -> Int? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let seconds = info.kp_proc.p_un.__p_starttime.tv_sec
        return seconds > 0 ? seconds : nil
    }

    /// Paths of the regular files a process holds open (`PROC_PIDFDVNODEPATHINFO`). Same user only.
    static func openFilePaths(_ pid: pid_t) -> [String] {
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: 4096)
        let stride = MemoryLayout<proc_fdinfo>.stride
        let capacity = Int32(descriptors.count * stride)
        let bytes = descriptors.withUnsafeMutableBytes { raw in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, capacity)
        }
        guard bytes > 0 else { return [] }
        var paths: [String] = []
        for descriptor in descriptors.prefix(Int(bytes) / stride) where descriptor.proc_fdtype == DescriptorType.vnode {
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { continue }
            paths.append(string(fromCArray: info.pvip.vip_path))
        }
        return paths
    }

    /// True when the current working directory of the process can be read. The path itself is not returned.
    static func canReadWorkingDirectory(_ pid: pid_t) -> Bool {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        return proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size
    }
}

/// Reads the socket descriptors of processes. Reuses its buffer between passes.
struct SocketScanner {
    private var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: 2048)
    private(set) var systemCalls = 0

    mutating func scan(pid: pid_t) -> ProcessSockets {
        var result = ProcessSockets(pid: pid)
        let stride = MemoryLayout<proc_fdinfo>.stride
        var bytes: Int32 = 0
        while true {
            errno = 0
            let capacity = Int32(descriptors.count * stride)
            bytes = descriptors.withUnsafeMutableBytes { raw in
                proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, capacity)
            }
            systemCalls += 1
            if bytes <= 0 {
                result.listErrno = errno == 0 ? EINVAL : errno
                return result
            }
            if bytes < capacity { break }
            descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: descriptors.count * 2)
        }
        let count = Int(bytes) / stride
        result.descriptorCount = count
        for index in 0..<count {
            let descriptor = descriptors[index]
            switch descriptor.proc_fdtype {
            case DescriptorType.socket:
                result.socketCount += 1
                readSocket(pid: pid, descriptor: descriptor.proc_fd, into: &result)
            case DescriptorType.channel, DescriptorType.nexus:
                result.channelCount += 1
            default:
                break
            }
        }
        return result
    }

    private mutating func readSocket(pid: pid_t, descriptor: Int32, into result: inout ProcessSockets) {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        systemCalls += 1
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDSOCKETINFO, &info, size) == size else {
            result.socketInfoFailures += 1
            return
        }
        let socket = info.psi
        if socket.soi_family == AF_UNIX {
            result.unixSocketCount += 1
            return
        }
        guard socket.soi_family == AF_INET || socket.soi_family == AF_INET6 else { return }
        let internet: in_sockinfo
        var tcpState: Int32?
        if socket.soi_kind == SocketKind.tcp {
            internet = socket.soi_proto.pri_tcp.tcpsi_ini
            tcpState = socket.soi_proto.pri_tcp.tcpsi_state
        } else if socket.soi_kind == SocketKind.inet {
            internet = socket.soi_proto.pri_in
        } else {
            return
        }
        let hasV4 = internet.insi_vflag & UInt8(INI_IPV4) != 0
        let hasV6 = internet.insi_vflag & UInt8(INI_IPV6) != 0
        let localBytes: [UInt8]
        let remoteBytes: [UInt8]
        if hasV4, !hasV6 {
            localBytes = withUnsafeBytes(of: internet.insi_laddr.ina_46.i46a_addr4) { Array($0) }
            remoteBytes = withUnsafeBytes(of: internet.insi_faddr.ina_46.i46a_addr4) { Array($0) }
        } else {
            localBytes = withUnsafeBytes(of: internet.insi_laddr.ina_6) { Array($0) }
            remoteBytes = withUnsafeBytes(of: internet.insi_faddr.ina_6) { Array($0) }
        }
        result.sockets.append(SocketEntry(
            pid: pid,
            descriptor: descriptor,
            family: socket.soi_family,
            kind: socket.soi_kind,
            transport: socket.soi_protocol,
            tcpState: tcpState,
            hasV4: hasV4,
            hasV6: hasV6,
            local: Endpoint(
                address: IPAddress(localBytes),
                port: UInt16(bigEndian: UInt16(truncatingIfNeeded: internet.insi_lport))
            ),
            remote: Endpoint(
                address: IPAddress(remoteBytes),
                port: UInt16(bigEndian: UInt16(truncatingIfNeeded: internet.insi_fport))
            ),
            receiveBuffered: socket.soi_rcv.sbi_cc,
            sendBuffered: socket.soi_snd.sbi_cc
        ))
    }

    /// One pass over every process. Returns the per-process results and how long the pass took.
    mutating func scanAll() -> (processes: [ProcessSockets], seconds: Double) {
        let start = monotonicSeconds()
        let results = LibProc.allPIDs().map { scan(pid: $0) }
        return (results, monotonicSeconds() - start)
    }
}

/// Identifies a socket across passes without holding the whole record.
struct SocketKey: Hashable, Sendable {
    let pid: pid_t
    let isTCP: Bool
    let localPort: UInt16
}

extension SocketEntry {
    var key: SocketKey { SocketKey(pid: pid, isTCP: isTCP, localPort: local.port) }
}
