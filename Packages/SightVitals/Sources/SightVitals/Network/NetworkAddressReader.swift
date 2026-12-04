// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore

/// Reads the IPv4 and IPv6 addresses assigned to each interface, with `getifaddrs(3)`.
enum NetworkAddressReader {
    /// One interface's addresses, in the order the system listed them.
    struct Addresses: Sendable, Equatable {
        var ipv4: [NetworkAddress] = []
        var ipv6: [NetworkAddress] = []
    }

    /// The addresses of every interface that has any, by interface name, or `nil` when the system did not answer.
    static func read() -> [ObservedString: Addresses]? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }

        var found: [ObservedString: Addresses] = [:]
        var next = list
        while let entry = next?.pointee {
            next = entry.ifa_next
            // Each entry has the interface's name and one address, of any family; the address's own length says how
            // many bytes it has, so it is checked before the address is read as an IPv4 or IPv6 one.
            guard let name = entry.ifa_name, let address = entry.ifa_addr else { continue }
            let length = Int(address.pointee.sa_len)
            let raw = UnsafeRawPointer(address)
            let interface = ObservedString(String(cString: name))
            switch Int32(address.pointee.sa_family) {
            case AF_INET where length >= MemoryLayout<sockaddr_in>.size:
                let bytes = withUnsafeBytes(of: raw.loadUnaligned(as: sockaddr_in.self).sin_addr) { Array($0) }
                if let text = NetworkAddressText.ipv4(bytes) {
                    found[interface, default: Addresses()].ipv4.append(NetworkAddress(text))
                }
            case AF_INET6 where length >= MemoryLayout<sockaddr_in6>.size:
                let bytes = withUnsafeBytes(of: raw.loadUnaligned(as: sockaddr_in6.self).sin6_addr) { Array($0) }
                if let text = NetworkAddressText.ipv6(bytes) {
                    found[interface, default: Addresses()].ipv6.append(NetworkAddress(text))
                }
            default:
                continue
            }
        }
        return found
    }
}
