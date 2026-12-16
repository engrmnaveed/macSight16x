// SPDX-License-Identifier: Apache-2.0

public extension SightFormatter {
    /// A port number as people write it: its digits alone, never grouped as a count ("443", "8787"), whatever the
    /// locale. Zero is no port, and nothing below zero or past 65535 is one, so a value that cannot be a port gives the
    /// placeholder, never "0" (copy guide §2 and §7).
    func port(_ value: Int) -> String {
        guard Self.ports.contains(value) else { return Self.placeholder }
        return String(value)
    }
}

extension SightFormatter {
    /// The ports a 16-bit number can name: 1 to 65535.
    private static let ports = 1 ... Int(UInt16.max)
}
