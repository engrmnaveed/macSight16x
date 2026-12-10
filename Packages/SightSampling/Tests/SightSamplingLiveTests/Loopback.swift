// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Sockets the test opens on the loopback address and closes itself: nothing leaves this Mac.
enum Loopback {
    enum Failure: Error {
        case call(String, Int32)
    }

    /// A TCP listener on 127.0.0.1, on a port the system picks: its descriptor and its port.
    static func listener() throws -> (descriptor: Int32, port: UInt16) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure.call("socket", errno) }
        var address = ipv4(port: 0)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(descriptor, 64) == 0 else {
            close(descriptor)
            throw Failure.call("bind or listen", errno)
        }
        var found = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &found) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        guard named == 0 else {
            close(descriptor)
            throw Failure.call("getsockname", errno)
        }
        return (descriptor, UInt16(bigEndian: found.sin_port))
    }

    /// A TCP socket connected to `port` on 127.0.0.1: over IPv4, or from an IPv6 socket to the IPv4-mapped address
    /// `::ffff:127.0.0.1`.
    static func connect(to port: UInt16, fromIPv6: Bool = false) throws -> Int32 {
        let descriptor = socket(fromIPv6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure.call("socket", errno) }
        let result: Int32
        if fromIPv6 {
            var address = sockaddr_in6()
            address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            address.sin6_family = sa_family_t(AF_INET6)
            address.sin6_port = port.bigEndian
            withUnsafeMutableBytes(of: &address.sin6_addr) { bytes in
                for (index, byte) in ([UInt8](repeating: 0, count: 10) + [0xFF, 0xFF, 127, 0, 0, 1]).enumerated() {
                    bytes[index] = byte
                }
            }
            result = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        } else {
            var address = ipv4(port: port)
            result = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard result == 0 else {
            close(descriptor)
            throw Failure.call("connect", errno)
        }
        return descriptor
    }

    /// A port on 127.0.0.1 that nothing holds now: one the system picked for a listener of the test's, which is closed.
    static func freePort() throws -> UInt16 {
        let (descriptor, port) = try listener()
        close(descriptor)
        return port
    }

    /// A TCP socket whose connection to `port` on 127.0.0.1 was refused, kept open: a socket in the closed state.
    static func refused(to port: UInt16) throws -> Int32 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure.call("socket", errno) }
        var address = ipv4(port: port)
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result != 0, errno == ECONNREFUSED else {
            close(descriptor)
            throw Failure.call("connect, which was to be refused", errno)
        }
        return descriptor
    }

    /// The next connection the listener has waiting.
    static func accept(_ listener: Int32) throws -> Int32 {
        let descriptor = Darwin.accept(listener, nil, nil)
        guard descriptor >= 0 else { throw Failure.call("accept", errno) }
        return descriptor
    }

    /// The local port of a socket.
    static func localPort(of descriptor: Int32) -> UInt16? {
        var found = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let named = withUnsafeMutablePointer(to: &found) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        guard named == 0 else { return nil }
        return withUnsafeBytes(of: &found) { bytes in
            // Both `sockaddr_in` and `sockaddr_in6` keep the port in network order right after the length and family.
            UInt16(bytes[2]) << 8 | UInt16(bytes[3])
        }
    }

    static func ipv4(port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: UInt32(0x7F00_0001).bigEndian)
        return address
    }
}
