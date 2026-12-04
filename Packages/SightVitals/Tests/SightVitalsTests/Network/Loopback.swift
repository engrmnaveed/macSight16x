// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch

/// Traffic on this Mac's loopback interface only, for checking the network source's counters. Nothing leaves the Mac.
enum Loopback {
    enum Failure: Error {
        case socket(Int32)
    }

    /// Sends `count` UDP datagrams of `size` bytes from one local socket to another, and reads them back.
    static func sendDatagrams(count: Int, size: Int) throws {
        let receiver = try socket(SOCK_DGRAM)
        defer { close(receiver) }
        let sender = try socket(SOCK_DGRAM)
        defer { close(sender) }
        var address = try bind(receiver)
        let payload = [UInt8](repeating: 0x5A, count: size)
        var buffer = [UInt8](repeating: 0, count: size)
        for _ in 0 ..< count {
            let sent = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(sender, payload, size, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard sent == size, recv(receiver, &buffer, size, 0) == size else { throw Failure.socket(errno) }
        }
    }

    /// Sends `total` bytes over one local TCP connection and waits until the other end has read them all.
    static func transfer(total: Int) async throws {
        let listener = try socket(SOCK_STREAM)
        defer { close(listener) }
        var address = try bind(listener)
        guard listen(listener, 1) == 0 else { throw Failure.socket(errno) }
        let client = try socket(SOCK_STREAM)
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else {
            close(client)
            throw Failure.socket(errno)
        }
        let server = accept(listener, nil, nil)
        guard server >= 0 else {
            close(client)
            throw Failure.socket(errno)
        }

        async let read: Int = onThread {
            defer { close(server) }
            var buffer = [UInt8](repeating: 0, count: 1 << 16)
            var received = 0
            while true {
                let count = Darwin.read(server, &buffer, buffer.count)
                guard count > 0 else { return received }
                received += count
            }
        }
        async let written: Int = onThread {
            defer { close(client) }
            let chunk = [UInt8](repeating: 0xA5, count: 1 << 16)
            var sent = 0
            while sent < total {
                let count = write(client, chunk, min(chunk.count, total - sent))
                guard count > 0 else { return sent }
                sent += count
            }
            return sent
        }
        let (receivedTotal, sentTotal) = await (read, written)
        guard receivedTotal == total, sentTotal == total else { throw Failure.socket(errno) }
    }

    private static func socket(_ type: Int32) throws -> Int32 {
        let descriptor = Darwin.socket(AF_INET, type, 0)
        guard descriptor >= 0 else { throw Failure.socket(errno) }
        return descriptor
    }

    /// Binds a socket to 127.0.0.1 on a port the system picks, and returns the bound address.
    private static func bind(_ descriptor: Int32) throws -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        guard bound else { throw Failure.socket(errno) }
        return address
    }

    /// Runs blocking work on a thread of its own, off the cooperative pool.
    private static func onThread<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: work())
            }
        }
    }
}
