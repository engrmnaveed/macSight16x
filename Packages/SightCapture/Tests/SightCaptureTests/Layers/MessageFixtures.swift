// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Builds messages of the protocols that TCP and UDP carry, on documentation addresses only.
extension Packet {
    static let cookie = hex("63825363")

    /// A DHCP message (RFC 2131 §2). The names are filled with zeros to the size of their fields.
    static func dhcp(
        _ options: [UInt8],
        operation: UInt8 = 1,
        hardware: (type: UInt8, length: UInt8) = (1, 6),
        flags: Int = 0x8000,
        serverName: [UInt8] = [],
        bootFile: [UInt8] = [],
        cookie: [UInt8] = cookie
    ) -> [UInt8] {
        func filled(_ bytes: [UInt8], _ size: Int) -> [UInt8] {
            precondition(bytes.count <= size, "more bytes than the field holds")
            return bytes + [UInt8](repeating: 0, count: size - bytes.count)
        }
        return [operation, hardware.type, hardware.length, 3] + hex("3903f326 0004") + u16(flags)
            + [192, 0, 2, 40, 192, 0, 2, 50, 192, 0, 2, 2, 192, 0, 2, 1]
            + filled(here, 16) + filled(serverName, 64) + filled(bootFile, 128) + cookie + options
    }

    /// A DHCP message in a datagram to a server's port, or to another, in an IPv4 packet.
    static func dhcpPacket(_ message: [UInt8], to port: Int = 67) -> [UInt8] {
        ipv4(17, udp(message, to: port))
    }

    /// One DHCP option: its code, its length and its value.
    static func option(_ code: UInt8, _ value: [UInt8]) -> [UInt8] {
        [code, UInt8(value.count)] + value
    }

    /// One DHCP option whose value is text.
    static func option(_ code: UInt8, _ value: String) -> [UInt8] {
        option(code, Array(value.utf8))
    }

    /// An HTTP message with these lines, the first of them its first, then the empty line and the content.
    static func http(_ lines: String..., content: String = "") -> [UInt8] {
        Array((lines.map { $0 + "\r\n" }.joined() + "\r\n" + content).utf8)
    }

    /// An HTTP message, or any other bytes, in a segment in an IPv4 packet. The message starts at byte 40.
    static func httpPacket(_ message: [UInt8]) -> [UInt8] {
        ipv4(6, tcp(message))
    }
}
