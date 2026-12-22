// SPDX-License-Identifier: Apache-2.0

/// The hardware address of a network interface: the six bytes of an IEEE 802 address (RFC 9542 §2).
public struct HardwareAddress: Sendable, Hashable {
    /// The six bytes, as the low 48 bits of a number whose most significant byte comes first.
    private let value: UInt64

    /// The low 48 bits of a number.
    init(value: UInt64) {
        self.value = value & 0xFFFF_FFFF_FFFF
    }

    /// The six bytes, in the order they are written.
    public var octets: [UInt8] {
        stride(from: 40, through: 0, by: -8).map { UInt8(truncatingIfNeeded: value >> UInt64($0)) }
    }

    /// The address in hex, each byte apart, in lower case: `00:00:5e:00:53:01`.
    public var text: String {
        octets.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined(separator: ":")
    }
}
