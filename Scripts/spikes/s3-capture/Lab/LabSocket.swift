// SPDX-License-Identifier: Apache-2.0

import Darwin
import S3Shared

/// An address and port to connect to.
struct SocketAddress: Equatable, Sendable {
    /// The address: 4 bytes for IPv4, 16 for IPv6.
    var bytes: [UInt8]
    var port: UInt16

    /// 127.0.0.1 or ::1.
    static func loopback(_ family: Family, port: UInt16) -> SocketAddress {
        switch family {
        case .ipv4: SocketAddress(bytes: [127, 0, 0, 1], port: port)
        case .ipv6: SocketAddress(bytes: [UInt8](repeating: 0, count: 15) + [1], port: port)
        }
    }

    var family: Family {
        bytes.count == 16 ? .ipv6 : .ipv4
    }

    /// Calls `body` with the address in the form the system takes.
    func withSystemAddress<Result>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Result) -> Result {
        var storage = sockaddr_storage()
        let length: Int
        switch family {
        case .ipv4:
            var address = sockaddr_in()
            length = MemoryLayout<sockaddr_in>.size
            address.sin_len = UInt8(length)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            withUnsafeMutableBytes(of: &address.sin_addr) { $0.copyBytes(from: bytes.prefix(4)) }
            withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: address, as: sockaddr_in.self) }
        case .ipv6:
            var address = sockaddr_in6()
            length = MemoryLayout<sockaddr_in6>.size
            address.sin6_len = UInt8(length)
            address.sin6_family = sa_family_t(AF_INET6)
            address.sin6_port = port.bigEndian
            withUnsafeMutableBytes(of: &address.sin6_addr) { $0.copyBytes(from: bytes.prefix(16)) }
            withUnsafeMutableBytes(of: &storage) { $0.storeBytes(of: address, as: sockaddr_in6.self) }
        }
        return withUnsafePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(length)) }
        }
    }

    /// The address in the storage a system call filled; nil when it is neither IPv4 nor IPv6.
    init?(_ storage: sockaddr_storage) {
        var storage = storage
        let family = Int32(storage.ss_family)
        let read = withUnsafeBytes(of: &storage) { raw -> (bytes: [UInt8], port: UInt16)? in
            switch family {
            case AF_INET:
                let address = raw.load(as: sockaddr_in.self)
                return (withUnsafeBytes(of: address.sin_addr) { Array($0) }, UInt16(bigEndian: address.sin_port))
            case AF_INET6:
                let address = raw.load(as: sockaddr_in6.self)
                return (withUnsafeBytes(of: address.sin6_addr) { Array($0) }, UInt16(bigEndian: address.sin6_port))
            default:
                return nil
            }
        }
        guard let read else {
            return nil
        }
        (bytes, port) = read
    }

    init(bytes: [UInt8], port: UInt16) {
        self.bytes = bytes
        self.port = port
    }
}

enum Family: CaseIterable, Sendable {
    case ipv4, ipv6

    var domain: Int32 {
        self == .ipv4 ? AF_INET : AF_INET6
    }
}

/// BSD sockets. Every socket is non-blocking and every wait has a deadline. A socket that receives is bound to the
/// loopback address only: `bound` takes a family, not an address, so none can be given a wildcard.
enum LabSocket {
    /// The most bytes given to one send or taken by one receive.
    static let chunkBytes = 65536
    /// The longest one wait, so that a loop looks at its deadline at least this often.
    static let waitMs: Int32 = 100

    /// A non-blocking socket that raises no signal when the other end is gone; -1 on failure.
    private static func open(_ family: Family, _ transport: Transport) -> Int32 {
        let descriptor = socket(family.domain, transport == .udp ? SOCK_DGRAM : SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            return -1
        }
        return prepared(descriptor)
    }

    private static func prepared(_ descriptor: Int32) -> Int32 {
        var one: Int32 = 1
        let flags = fcntl(descriptor, F_GETFL, 0)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0,
              fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0,
              setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0
        else {
            close(descriptor)
            return -1
        }
        return descriptor
    }

    /// A socket bound to the loopback address on a port the system picks, listening if it is TCP; nil on failure.
    static func bound(_ family: Family, _ transport: Transport) -> (descriptor: Int32, address: SocketAddress)? {
        let descriptor = open(family, transport)
        guard descriptor >= 0 else {
            return nil
        }
        let isBound = SocketAddress.loopback(family, port: 0).withSystemAddress { bind(descriptor, $0, $1) == 0 }
        guard isBound, transport == .udp || listen(descriptor, 64) == 0, let address = localAddress(descriptor) else {
            close(descriptor)
            return nil
        }
        return (descriptor, address)
    }

    /// Joins a UDP socket to the other end's address, so that it takes datagrams from there only.
    static func join(_ descriptor: Int32, to address: SocketAddress) -> Bool {
        address.withSystemAddress { Darwin.connect(descriptor, $0, $1) == 0 }
    }

    /// A TCP connection to `address`; -1 when it was not made by `deadline`.
    static func connect(to address: SocketAddress, untilNs deadline: UInt64) -> Int32 {
        let descriptor = open(address.family, .tcp)
        guard descriptor >= 0 else {
            return -1
        }
        let started = address.withSystemAddress {
            Darwin.connect(descriptor, $0, $1) == 0 || errno == EINPROGRESS
        }
        var problem: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        guard started, wait(descriptor, for: Int16(POLLOUT), untilNs: deadline),
              getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &problem, &length) == 0, problem == 0
        else {
            close(descriptor)
            return -1
        }
        return descriptor
    }

    /// Takes one connection by `deadline`; -1 when none came.
    static func accept(_ listener: Int32, untilNs deadline: UInt64) -> Int32 {
        guard wait(listener, for: Int16(POLLIN), untilNs: deadline) else {
            return -1
        }
        let connection = Darwin.accept(listener, nil, nil)
        return connection >= 0 ? prepared(connection) : -1
    }

    static func localAddress(_ descriptor: Int32) -> SocketAddress? {
        address { getsockname(descriptor, $0, $1) }
    }

    static func remoteAddress(_ descriptor: Int32) -> SocketAddress? {
        address { getpeername(descriptor, $0, $1) }
    }

    private static func address(
        _ ask: (UnsafeMutablePointer<sockaddr>, UnsafeMutablePointer<socklen_t>) -> Int32
    ) -> SocketAddress? {
        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let status = withUnsafeMutablePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { ask($0, &length) }
        }
        return status == 0 ? SocketAddress(storage) : nil
    }

    /// Waits for `events` on a socket. False when `deadline` came first.
    static func wait(_ descriptor: Int32, for events: Int16, untilNs deadline: UInt64) -> Bool {
        while uptimeNanoseconds() < deadline {
            var entry = pollfd(fd: descriptor, events: events, revents: 0)
            if poll(&entry, 1, waitMs) > 0 {
                return true
            }
        }
        return false
    }

    /// Sends `count` pattern bytes from one connected TCP socket to another of this process, on one thread, and reads
    /// them at the other end. Gives how many arrived by `deadline`.
    static func pump(from sender: Int32, to receiver: Int32, count: UInt64, untilNs deadline: UInt64) -> UInt64 {
        let pattern = [UInt8](repeating: Fixed.patternByte, count: chunkBytes)
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        var sent: UInt64 = 0
        var received: UInt64 = 0
        while received < count, uptimeNanoseconds() < deadline {
            var entries = [
                pollfd(fd: sender, events: sent < count ? Int16(POLLOUT) : 0, revents: 0),
                pollfd(fd: receiver, events: Int16(POLLIN), revents: 0),
            ]
            guard poll(&entries, 2, waitMs) > 0 else {
                continue
            }
            if entries[0].revents & Int16(POLLOUT) != 0 {
                let size = Int(min(UInt64(chunkBytes), count - sent))
                let written = pattern.withUnsafeBytes { Darwin.send(sender, $0.baseAddress, size, 0) }
                sent += UInt64(max(written, 0))
            }
            if entries[1].revents != 0 {
                let read = buffer.withUnsafeMutableBytes { Darwin.recv(receiver, $0.baseAddress, $0.count, 0) }
                if read > 0 {
                    received += UInt64(read)
                } else if read == 0 || (errno != EAGAIN && errno != EINTR) {
                    break
                }
            }
        }
        return received
    }

    /// Sends a short message whole; false when it could not by `deadline`.
    static func send(_ descriptor: Int32, _ message: [UInt8], untilNs deadline: UInt64) -> Bool {
        var sent = 0
        while sent < message.count, wait(descriptor, for: Int16(POLLOUT), untilNs: deadline) {
            let written = message.withUnsafeBytes { buffer in
                Darwin.send(descriptor, buffer.baseAddress?.advanced(by: sent), buffer.count - sent, 0)
            }
            if written > 0 {
                sent += written
            } else if errno != EAGAIN, errno != EINTR {
                break
            }
        }
        return sent == message.count
    }

    /// Reads up to `limit` bytes and drops them, until the other end closes, or `deadline`. Gives how many came.
    static func drain(_ descriptor: Int32, limit: Int, untilNs deadline: UInt64) -> Int {
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        var received = 0
        while received < limit, wait(descriptor, for: Int16(POLLIN), untilNs: deadline) {
            let size = min(chunkBytes, limit - received)
            let read = buffer.withUnsafeMutableBytes { Darwin.recv(descriptor, $0.baseAddress, size, 0) }
            if read > 0 {
                received += read
            } else if read == 0 || (errno != EAGAIN && errno != EINTR) {
                break
            }
        }
        return received
    }
}
