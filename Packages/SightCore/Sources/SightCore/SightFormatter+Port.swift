// SPDX-License-Identifier: Apache-2.0

public extension SightFormatter {
    /// A port number as people write it: its digits alone, never grouped as a count ("443", "8787"), whatever the
    /// locale. Zero is no port, and nothing below zero or past 65535 is one, so a value that cannot be a port gives the
    /// placeholder, never "0" (copy guide §2 and §7).
    func port(_ value: Int) -> String {
        guard Self.ports.contains(value) else { return Self.placeholder }
        return String(value)
    }

    /// A far end as one text: `address`, which the caller wrote from the address's bytes, then ":" and the port, with
    /// an IPv6 address in square brackets before a port ("203.0.113.77:443", "[2001:db8::7]:443"; RFC 3986 §3.2.2).
    /// `isIPv6` is the address's family, which the caller knows from its bytes: it is never read from the text. A port
    /// that cannot be right is left out with its colon, and the address then stands alone, not bracketed: never ":0".
    func endpoint(address: String, isIPv6: Bool, port: Int) -> String {
        guard Self.ports.contains(port) else { return address }
        return (isIPv6 ? "[" + address + "]" : address) + ":" + String(port)
    }
}

extension SightFormatter {
    /// The ports a 16-bit number can name: 1 to 65535.
    private static let ports = 1 ... Int(UInt16.max)
}
