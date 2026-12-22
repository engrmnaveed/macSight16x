// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Shared

/// BSD sockets on the loopback interface only: 127.0.0.1 and ::1, never a wildcard address. Every socket is
/// non-blocking, every wait is a `poll` with a deadline, and every loop ends at its count or at its deadline.
enum LoopbackSocket {
    /// The most one `poll` waits, so that a loop looks at its deadline again at least this often.
    static let pollSliceMs: Int32 = 100
    /// Bytes handed to one `send`.
    static let chunkBytes = 65536

    /// A socket of the family and transport, non-blocking, that raises no signal on a closed peer; -1 on failure.
    static func open(_ family: Family, _ transport: Transport) -> Int32 {
        let domain = family == .ipv6 ? AF_INET6 : AF_INET
        let descriptor = socket(domain, transport == .udp ? SOCK_DGRAM : SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            return -1
        }
        var one: Int32 = 1
        let flags = fcntl(descriptor, F_GETFL, 0)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0,
              setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0
        else {
            close(descriptor)
            return -1
        }
        return descriptor
    }

    /// Calls `body` with the loopback address of the family and `port`.
    static func withAddress<Result>(
        _ family: Family,
        port: UInt16,
        _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result
    ) -> Result {
        if family == .ipv6 {
            var address = sockaddr_in6()
            address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            address.sin6_family = sa_family_t(AF_INET6)
            address.sin6_port = port.bigEndian
            address.sin6_addr = in6addr_loopback
            return withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body(
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in6>.size)
                ) }
            }
        }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: UInt32(0x7F00_0001).bigEndian)
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    /// A socket bound to the loopback address and `port` (0 for one the system picks), listening if it is TCP, and the
    /// port it is bound to; nil when the port is taken or anything else fails.
    static func bound(_ family: Family, _ transport: Transport, port: UInt16) -> (descriptor: Int32, port: UInt16)? {
        let descriptor = open(family, transport)
        guard descriptor >= 0 else {
            return nil
        }
        var one: Int32 = 1
        _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        let isBound = withAddress(family, port: port) { bind(descriptor, $0, $1) == 0 }
        guard isBound, transport == .udp || listen(descriptor, 128) == 0, let boundPort = localPort(descriptor) else {
            close(descriptor)
            return nil
        }
        return (descriptor, boundPort)
    }

    /// The local port of a socket.
    static func localPort(_ descriptor: Int32) -> UInt16? {
        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let named = withUnsafeMutablePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) == 0 }
        }
        guard named else {
            return nil
        }
        // The port stands at the same place in both families' addresses, after the length and the family.
        return withUnsafePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin_port) }
        }
    }

    /// Waits for `events` on a socket until `deadline` (on `SystemClock`). False when the deadline came first.
    static func wait(_ descriptor: Int32, for events: Int16, untilNs deadline: UInt64) -> Bool {
        let now = uptimeNanoseconds()
        guard deadline > now else {
            return false
        }
        let left = Int32(clamping: (deadline - now + Nanoseconds.millisecond - 1) / Nanoseconds.millisecond)
        var entry = pollfd(fd: descriptor, events: events, revents: 0)
        return poll(&entry, 1, min(left, pollSliceMs)) > 0
    }

    /// Takes one connection, by `deadline`; -1 when none came. The connection is made non-blocking.
    static func accept(_ listener: Int32, untilNs deadline: UInt64) -> Int32 {
        while uptimeNanoseconds() < deadline {
            guard wait(listener, for: Int16(POLLIN), untilNs: deadline) else {
                continue
            }
            let connection = Darwin.accept(listener, nil, nil)
            if connection >= 0 {
                var one: Int32 = 1
                let flags = fcntl(connection, F_GETFL, 0)
                _ = fcntl(connection, F_SETFL, flags | O_NONBLOCK)
                _ = setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
                return connection
            }
        }
        return -1
    }

    /// Connects a new socket to the loopback address and `port`, by `deadline`; -1 when it could not.
    static func connect(_ family: Family, _ transport: Transport, port: UInt16, untilNs deadline: UInt64) -> Int32 {
        let descriptor = open(family, transport)
        guard descriptor >= 0 else {
            return -1
        }
        let started = withAddress(family, port: port) { Darwin.connect(descriptor, $0, $1) == 0 || errno == EINPROGRESS
        }
        guard started, finishConnecting(descriptor, untilNs: deadline) else {
            close(descriptor)
            return -1
        }
        return descriptor
    }

    /// Waits for a connection under way to be made, by `deadline`.
    static func finishConnecting(_ descriptor: Int32, untilNs deadline: UInt64) -> Bool {
        while uptimeNanoseconds() < deadline {
            guard wait(descriptor, for: Int16(POLLOUT), untilNs: deadline) else {
                continue
            }
            var problem: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            return getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &problem, &length) == 0 && problem == 0
        }
        return false
    }

    /// How a send or a receive on a connection came to its end.
    enum Ending: Sendable, Equatable {
        /// Every byte asked for went.
        case finished
        /// The other end closed first.
        case closedByPeer
        /// The deadline came first.
        case timedOut
        /// The socket gave an error, with its number.
        case failed(Int32)
    }

    /// Sends `count` bytes of a fixed pattern, by `deadline`. Gives how many were sent.
    static func send(_ descriptor: Int32, count: UInt64, untilNs deadline: UInt64) -> UInt64 {
        sending(descriptor, count: count, untilNs: deadline).bytes
    }

    /// `send`, and how it ended.
    static func sending(
        _ descriptor: Int32, count: UInt64, untilNs deadline: UInt64
    ) -> (bytes: UInt64, ending: Ending) {
        let pattern = [UInt8](repeating: 0x53, count: chunkBytes)
        var sent: UInt64 = 0
        while sent < count, uptimeNanoseconds() < deadline {
            guard wait(descriptor, for: Int16(POLLOUT), untilNs: deadline) else {
                continue
            }
            let size = Int(min(UInt64(chunkBytes), count - sent))
            let written = pattern.withUnsafeBytes { Darwin.send(descriptor, $0.baseAddress, size, 0) }
            let problem = errno
            if written > 0 {
                sent += UInt64(written)
            } else if written < 0, problem != EAGAIN, problem != EINTR {
                return (sent, .failed(problem))
            }
        }
        return (sent, sent == count ? .finished : .timedOut)
    }

    /// Reads up to `count` bytes, by `deadline`, and throws them away. Gives how many were read; it stops early when
    /// the other end closes.
    static func receive(_ descriptor: Int32, count: UInt64, untilNs deadline: UInt64) -> UInt64 {
        receiving(descriptor, count: count, untilNs: deadline).bytes
    }

    /// `receive`, and how it ended.
    static func receiving(
        _ descriptor: Int32, count: UInt64, untilNs deadline: UInt64
    ) -> (bytes: UInt64, ending: Ending) {
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        var received: UInt64 = 0
        while received < count, uptimeNanoseconds() < deadline {
            guard wait(descriptor, for: Int16(POLLIN), untilNs: deadline) else {
                continue
            }
            let size = Int(min(UInt64(chunkBytes), count - received))
            let read = buffer.withUnsafeMutableBytes { Darwin.recv(descriptor, $0.baseAddress, size, 0) }
            let problem = errno
            if read > 0 {
                received += UInt64(read)
            } else if read == 0 {
                return (received, .closedByPeer)
            } else if problem != EAGAIN, problem != EINTR {
                return (received, .failed(problem))
            }
        }
        return (received, received == count ? .finished : .timedOut)
    }

    /// Waits until `deadline` on two connected sockets on which nothing is due. Gives how one of them ended, as soon as
    /// it does, or nil when both were still open at the deadline. It reads nothing from either.
    static func quiet(_ one: Int32, _ other: Int32, untilNs deadline: UInt64) -> Ending? {
        while true {
            let now = uptimeNanoseconds()
            guard deadline > now else {
                return nil
            }
            let left = Int32(clamping: (deadline - now + Nanoseconds.millisecond - 1) / Nanoseconds.millisecond)
            var entries = [one, other].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            guard poll(&entries, nfds_t(entries.count), min(left, pollSliceMs)) > 0 else {
                continue
            }
            for entry in entries where entry.revents != 0 {
                var byte: UInt8 = 0
                let read = recv(entry.fd, &byte, 1, Int32(MSG_PEEK))
                let problem = errno
                if read == 0 {
                    return .closedByPeer
                }
                if read > 0 {
                    // Neither end sends while the connection is quiet, so a byte here is not one of the lab's.
                    return .failed(EBADMSG)
                }
                if problem != EAGAIN, problem != EINTR {
                    return .failed(problem)
                }
            }
        }
    }
}

/// Runs blocking work on a thread of its own, and gives its result to the task that waits for it.
func onThread<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
    await withCheckedContinuation { continuation in
        let thread = Thread { continuation.resume(returning: work()) }
        thread.start()
    }
}
