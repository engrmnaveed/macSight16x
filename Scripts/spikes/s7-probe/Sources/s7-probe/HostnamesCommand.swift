// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `hostnames`: what name can be attached to a remote address when there is no filter.
enum HostnamesCommand {
    static func run(_ options: Options) {
        var scanner = SocketScanner()
        var addresses = Set<IPAddress>()
        var connected = 0
        for result in scanner.scanAll().processes {
            for socket in result.sockets where socket.isConnected {
                connected += 1
                if socket.remote.address.reach == .publicInternet { addresses.insert(socket.remote.address) }
            }
        }
        Out.section("Remote endpoints visible right now (libproc)")
        Out.row("sockets with a remote endpoint", connected)
        Out.row("distinct public remote addresses", addresses.count)
        Out.row("  IPv4", addresses.filter(\.isV4).count)
        Out.row("  IPv6", addresses.filter { !$0.isV4 }.count)
        Out.note("libproc returns addresses and ports only. No interface in this probe returns the")
        Out.note("name the program asked for. The private statistics framework has no name field either.")

        guard options.has("reverse") else {
            Out.note("Run again with --reverse to time reverse lookups. That sends DNS queries.")
            return
        }
        let limit = options.int("limit", default: 40)
        let sample = Array(addresses.sorted { $0.text < $1.text }.prefix(limit))
        var named = 0
        var times: [Double] = []
        var suffixes = Tally<String>()
        var echoesAddress = 0
        for address in sample {
            let start = monotonicSeconds()
            let name = reverseName(address)
            times.append(monotonicSeconds() - start)
            guard let name else { continue }
            named += 1
            let labels = name.split(separator: ".")
            suffixes.add(labels.suffix(2).joined(separator: "."))
            if looksLikeAddressEcho(name, address) { echoesAddress += 1 }
        }
        Out.section("Reverse lookup (getnameinfo with NI_NAMEREQD), \(sample.count) addresses")
        Out.row("addresses with a reverse name", "\(named) (\(percent(named, of: sample.count)))")
        Out.row("  names that just spell out the address", echoesAddress)
        Out.row("lookup time, median", milliseconds(times.percentile(0.5)))
        Out.row("lookup time, 95th percentile", milliseconds(times.percentile(0.95)))
        Out.row("lookup time, total", milliseconds(times.reduce(0, +)))
        if options.has("detail") {
            Out.section("Detail (machine-specific; do not paste into public documents)")
            Out.row("last two labels of the names", suffixes.summary)
        }
    }

    private static func reverseName(_ address: IPAddress) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status: Int32
        if address.isV4 {
            var socketAddress = sockaddr_in()
            socketAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            socketAddress.sin_family = sa_family_t(AF_INET)
            withUnsafeMutableBytes(of: &socketAddress.sin_addr) { $0.copyBytes(from: address.bytes) }
            status = withUnsafePointer(to: &socketAddress) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size), &host, socklen_t(host.count), nil, 0, NI_NAMEREQD)
                }
            }
        } else {
            var socketAddress = sockaddr_in6()
            socketAddress.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            socketAddress.sin6_family = sa_family_t(AF_INET6)
            withUnsafeMutableBytes(of: &socketAddress.sin6_addr) { $0.copyBytes(from: address.bytes) }
            status = withUnsafePointer(to: &socketAddress) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in6>.size), &host, socklen_t(host.count), nil, 0, NI_NAMEREQD)
                }
            }
        }
        guard status == 0 else { return nil }
        return String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// True for names such as `host-203-0-113-7.example.net`, which restate the address.
    private static func looksLikeAddressEcho(_ name: String, _ address: IPAddress) -> Bool {
        guard address.isV4 else { return false }
        let octets = address.bytes.map { String($0) }
        let digits = name.split(whereSeparator: { !$0.isNumber }).map(String.init)
        return octets.filter { digits.contains($0) }.count >= 3
    }
}
