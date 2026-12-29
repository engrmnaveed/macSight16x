// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The only sockets the lab opens: TCP on 127.0.0.1. The address is written here once and nothing hands another in, so
/// no part of the lab can listen on the network or reach it.
enum Loopback {
    /// A socket call that failed, and its error number.
    struct Failure: Error {
        let call: String
        let number: Int32
    }

    /// The address, in host order.
    private static let address: UInt32 = 0x7F00_0001

    /// How many connections may wait to be accepted.
    private static let backlog: Int32 = 128

    /// A listener on a port the system picks: its descriptor and its port.
    static func listener() throws(Failure) -> (descriptor: Int32, port: UInt16) {
        let descriptor = try open()
        do throws(Failure) {
            var address = name(port: 0)
            guard with(&address, { bind(descriptor, $0, $1) }) == 0 else { throw Failure(call: "bind", number: errno) }
            guard listen(descriptor, backlog) == 0 else { throw Failure(call: "listen", number: errno) }
            var found = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let named = withUnsafeMutablePointer(to: &found) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
            }
            guard named == 0 else { throw Failure(call: "getsockname", number: errno) }
            return (descriptor, UInt16(bigEndian: found.sin_port))
        } catch {
            close(descriptor)
            throw error
        }
    }

    /// The next connection a listener has waiting, and the port it comes from, or `nil` when there is none.
    static func accept(_ listener: Int32) -> (descriptor: Int32, port: UInt16)? {
        var peer = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let descriptor = withUnsafeMutablePointer(to: &peer) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(listener, $0, &length) }
        }
        guard descriptor >= 0 else { return nil }
        quiet(descriptor)
        return (descriptor, UInt16(bigEndian: peer.sin_port))
    }

    /// A socket connected to a port.
    static func connect(to port: UInt16) throws(Failure) -> Int32 {
        let descriptor = try open()
        var address = name(port: port)
        guard with(&address, { Darwin.connect(descriptor, $0, $1) }) == 0 else {
            let number = errno
            close(descriptor)
            throw Failure(call: "connect", number: number)
        }
        return descriptor
    }

    private static func open() throws(Failure) -> Int32 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure(call: "socket", number: errno) }
        quiet(descriptor)
        return descriptor
    }

    /// A write to a socket whose other end is gone fails, and ends no process.
    private static func quiet(_ descriptor: Int32) {
        var isOn: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &isOn, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func name(port: UInt16) -> sockaddr_in {
        var name = sockaddr_in()
        name.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        name.sin_family = sa_family_t(AF_INET)
        name.sin_port = port.bigEndian
        name.sin_addr = in_addr(s_addr: address.bigEndian)
        return name
    }

    private static func with(
        _ address: inout sockaddr_in,
        _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                call($0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }
}
