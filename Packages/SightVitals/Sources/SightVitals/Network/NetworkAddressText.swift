// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Writes an interface's address as text, from the bytes the system gave.
enum NetworkAddressText {
    /// An IPv4 address in dotted form, or `nil` unless there are exactly 4 bytes.
    static func ipv4(_ bytes: [UInt8]) -> String? {
        guard bytes.count == 4 else { return nil }
        return text(bytes, family: AF_INET)
    }

    /// An IPv6 address in its shortest form, or `nil` unless there are exactly 16 bytes.
    ///
    /// BSD network code has a convention (from KAME) of putting a link-local address's interface index into its third
    /// and fourth bytes. Those bytes are always zero in a link-local address (fe80::/10), so they are cleared before
    /// writing it; `getifaddrs` on macOS 27.2 left them zero already. The interface is named elsewhere, so the text
    /// has no zone (`%en0`).
    static func ipv6(_ bytes: [UInt8]) -> String? {
        guard bytes.count == 16 else { return nil }
        var address = bytes
        if address[0] == 0xFE, address[1] & 0xC0 == 0x80 {
            address[2] = 0
            address[3] = 0
        }
        return text(address, family: AF_INET6)
    }

    private static func text(_ bytes: [UInt8], family: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let capacity = socklen_t(buffer.count)
        let written = bytes.withUnsafeBytes { address in
            buffer.withUnsafeMutableBufferPointer { inet_ntop(family, address.baseAddress, $0.baseAddress, capacity) }
        }
        guard written != nil else { return nil }
        return String(validating: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
