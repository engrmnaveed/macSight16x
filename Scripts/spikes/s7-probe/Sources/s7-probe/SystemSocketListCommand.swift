// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// UNDOCUMENTED LAYOUT. MEASUREMENT ONLY.
//
// The `net.inet.tcp.pcblist_n` and `net.inet.udp.pcblist_n` sysctls return the kernel's socket
// list, the data behind the system's `netstat` tool. The names are visible through `sysctl`,
// but the record layout is in no public header. This file relies on only two things about it:
// every record starts with a 32-bit length and a 32-bit kind, and a socket record holds the
// owning uid and the last pid that used the socket. The offsets of those two fields are not
// assumed; they are found by locating a socket this process has just opened.
//
// The question it answers: is the system-wide socket list open to a program with no
// entitlement, or only the caller's own sockets?

/// `socket-list`: who can read the kernel's system-wide socket list.
enum SystemSocketListCommand {
    private static let socketRecordKind: UInt32 = 0x001

    static func run(_ options: Options) {
        for (name, label) in [("net.inet.tcp.pcblist_n", "TCP"), ("net.inet.udp.pcblist_n", "UDP")] {
            inspect(sysctlName: name, label: label)
        }
    }

    private static func inspect(sysctlName: String, label: String) {
        Out.section("UNDOCUMENTED LAYOUT: \(sysctlName) (\(label))")
        // A socket of our own, so that our pid and uid appear in the list.
        let marker = socket(AF_INET, label == "TCP" ? SOCK_STREAM : SOCK_DGRAM, 0)
        defer { if marker >= 0 { close(marker) } }
        if marker >= 0 {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            _ = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(marker, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        var length = 0
        guard sysctlbyname(sysctlName, nil, &length, nil, 0) == 0, length > 0 else {
            Out.row("read", "refused: \(errnoName(errno))")
            return
        }
        length += length / 4
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctlbyname(sysctlName, &buffer, &length, nil, 0) == 0 else {
            Out.row("read", "refused: \(errnoName(errno))")
            return
        }
        Out.row("read", "allowed, \(length) bytes")

        // Walk the records: a header first, then length-prefixed items padded to eight bytes.
        var records: [(offset: Int, length: Int)] = []
        buffer.withUnsafeBytes { raw in
            guard length >= 4 else { return }
            var offset = Int(raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self))
            offset = (offset + 7) & ~7
            while offset + 8 <= length {
                let recordLength = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                let kind = raw.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)
                guard recordLength >= 8, offset + recordLength <= length else { break }
                if kind == socketRecordKind { records.append((offset, recordLength)) }
                offset += (recordLength + 7) & ~7
            }
        }
        Out.row("socket records", records.count)
        guard let first = records.first else { return }

        // Find where the pid sits by looking for our own pid in exactly one record.
        let own = UInt32(getpid())
        var pidOffset: Int?
        buffer.withUnsafeBytes { raw in
            for candidate in stride(from: 8, to: first.length - 3, by: 4) {
                let matches = records.filter {
                    candidate + 4 <= $0.length
                        && raw.loadUnaligned(fromByteOffset: $0.offset + candidate, as: UInt32.self) == own
                }
                if matches.count == 1 {
                    pidOffset = candidate
                    break
                }
            }
        }
        guard let pidOffset else {
            Out.row("pid field", "not located; layout differs from what this probe expects")
            return
        }
        Out.row("pid field located at byte", pidOffset)

        var owners = Tally<String>()
        var pids = Set<UInt32>()
        buffer.withUnsafeBytes { raw in
            for record in records where pidOffset + 4 <= record.length {
                let pid = raw.loadUnaligned(fromByteOffset: record.offset + pidOffset, as: UInt32.self)
                pids.insert(pid)
                owners.add(pid == 0 ? "kernel (pid 0)" : LibProc.entry(pid_t(pid)).owner.rawValue)
            }
        }
        Out.row("distinct pids", pids.count)
        Out.row("sockets by owner of the last pid", owners.summary)
    }
}
