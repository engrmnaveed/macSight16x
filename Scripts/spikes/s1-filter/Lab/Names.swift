// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Network
@testable import S1Shared
import Synchronization

/// `names` (question 9): three connections, each to one of the lab's fixed names on `LabFixed.remotePort`, each found a
/// different way, so that the filter's name counts (`LabName`) can be read against them. Nothing is sent on any of
/// them. No address or name the system gives back is kept: only how each ended, how long it took and an error number.
enum Names {
    static let timeoutNs: UInt64 = 10 * Nanoseconds.second
    /// The most addresses the socket case counts.
    static let addressLimit = 16

    static func run() async -> NamesRecord {
        let byName = await connect(NetworkConnector.remote(LabFixed.systemResolverName), name: .systemResolverName)
        let bySocket = await onThread { socketCase() }
        let byOwnResolver = await connect(
            NetworkConnector.remote(LabFixed.ownResolverName, parameters: ownResolverParameters),
            name: .ownResolverName
        )
        return NamesRecord(timeoutMs: Nanoseconds.asMilliseconds(timeoutNs), cases: [byName, bySocket, byOwnResolver])
    }

    /// Case A: `NWConnection` by name, through the system resolver. Case D: the same, with the lab's own encrypted
    /// resolver required.
    static func connect(_ connector: NetworkConnector, name: LabName) async -> NameCaseRecord {
        let (outcome, elapsedNs) = await withCheckedContinuation { continuation in
            connector.start(timeoutNs: timeoutNs) { continuation.resume(returning: ($0, $1)) }
        }
        return NameCaseRecord(name: name, outcome: outcome, elapsedNs: elapsedNs)
    }

    /// Parameters that require an encrypted resolver for the connection's name, with Cloudflare's DNS over HTTPS
    /// (`LabFixed.resolverURL`) where the system has none of its own (ruling L8). Whether the lookup then runs in this
    /// process or in the system's resolver is **Verify** (session 2.3).
    static func ownResolverParameters() -> NWParameters {
        let parameters = NWParameters.tcp
        let context = NWParameters.PrivacyContext(description: "s1-lab names")
        if let url = URL(string: LabFixed.resolverURL) {
            let servers = LabFixed.resolverAddresses.compactMap { address -> NWEndpoint? in
                let port = NWEndpoint.Port(integerLiteral: LabFixed.resolverPort)
                if let four = IPv4Address(address) {
                    return .hostPort(host: .ipv4(four), port: port)
                }
                return IPv6Address(address).map { .hostPort(host: .ipv6($0), port: port) }
            }
            context.requireEncryptedNameResolution(true, fallbackResolver: .https(url, serverAddresses: servers))
        }
        parameters.setPrivacyContext(context)
        return parameters
    }

    /// Case C: `getaddrinfo` for `LabFixed.socketName`, then a BSD socket connected to the first address it gave, on a
    /// thread of its own. The lookup has no deadline of its own: it is given the case's, and a lookup still running
    /// then
    /// is left to end with the lab.
    static func socketCase() -> NameCaseRecord {
        var record = NameCaseRecord(name: .socketName, outcome: .notResolved)
        let began = uptimeNanoseconds()
        let deadline = began + timeoutNs
        let lookup = Lookup()
        let thread = Thread { lookup.run() }
        thread.start()
        while !lookup.isDone, uptimeNanoseconds() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }
        guard let found = lookup.result else {
            record.outcome = .timedOut
            record.elapsedNs = uptimeNanoseconds() - began
            return record
        }
        record.addresses = found.count
        record.errorCode = found.error
        if let address = found.first {
            let connected = address.withAddress { connectStream(family: address.family, $0, $1, untilNs: deadline) }
            record.outcome = connected.ok ? .ready : (uptimeNanoseconds() >= deadline ? .timedOut : .failed)
            record.errorCode = connected.error
        }
        record.elapsedNs = uptimeNanoseconds() - began
        return record
    }

    /// Connects a new TCP socket to an address, by `deadline`, and closes it at once.
    static func connectStream(
        family: Int32,
        _ address: UnsafePointer<sockaddr>,
        _ length: socklen_t,
        untilNs deadline: UInt64
    ) -> (ok: Bool, error: Int32) {
        let descriptor = LoopbackSocket.open(family == AF_INET6 ? .ipv6 : .ipv4, .tcp)
        guard descriptor >= 0 else {
            return (false, errno)
        }
        defer { close(descriptor) }
        guard Darwin.connect(descriptor, address, length) == 0 || errno == EINPROGRESS else {
            return (false, errno)
        }
        return (LoopbackSocket.finishConnecting(descriptor, untilNs: deadline), 0)
    }
}

/// One `getaddrinfo` lookup of `LabFixed.socketName`, run on its own thread, whose answer is only counted and used to
/// connect: no address is kept.
final class Lookup: Sendable {
    /// The first address the lookup gave, as bytes to connect to, and how many it gave.
    struct Found: Sendable {
        var count = 0
        var error: Int32 = 0
        var first: Address?
    }

    /// An address as the system gave it, to hand back to `connect`.
    struct Address: Sendable {
        var family: Int32
        var bytes: [UInt8]

        func withAddress<Result>(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Result) -> Result {
            var storage = sockaddr_storage()
            let length = min(bytes.count, MemoryLayout<sockaddr_storage>.size)
            withUnsafeMutableBytes(of: &storage) { $0.copyBytes(from: bytes[0 ..< length]) }
            return withUnsafePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(length)) }
            }
        }
    }

    private let state = Mutex<Found?>(nil)

    var isDone: Bool {
        state.withLock { $0 != nil }
    }

    var result: Found? {
        state.withLock { $0 }
    }

    func run() {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var list: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(LabFixed.socketName, String(LabFixed.remotePort), &hints, &list)
        var found = Found(error: status)
        var entry = list
        while let current = entry, found.count < Names.addressLimit {
            let info = current.pointee
            if found.first == nil, let address = info.ai_addr {
                let bytes = UnsafeRawBufferPointer(start: address, count: Int(info.ai_addrlen))
                found.first = Address(family: info.ai_family, bytes: Array(bytes))
            }
            found.count += 1
            entry = info.ai_next
        }
        if list != nil {
            freeaddrinfo(list)
        }
        state.withLock { $0 = found }
    }
}
