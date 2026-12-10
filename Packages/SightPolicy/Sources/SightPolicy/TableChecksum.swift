// SPDX-License-Identifier: Apache-2.0

/// The CRC-32 the decision table carries: the IEEE 802.3 polynomial, reflected (0xEDB88320), starting from all ones
/// and inverted at the end, as zlib and PNG use it. Written here from that definition; it catches a table damaged on
/// its way to the filter, not a forged one.
enum TableChecksum {
    /// The remainder of each byte value, worked out once.
    private static let remainders: [UInt32] = (0 ..< 256).map { value in
        var remainder = UInt32(value)
        for _ in 0 ..< 8 {
            remainder = remainder & 1 == 1 ? (remainder >> 1) ^ 0xEDB8_8320 : remainder >> 1
        }
        return remainder
    }

    /// The CRC-32 of the bytes from `start` to the end. A start past the end gives the CRC-32 of no bytes.
    static func crc32(_ bytes: [UInt8], from start: Int) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        var index = max(0, start)
        while index < bytes.count {
            crc = (crc >> 8) ^ remainders[Int((crc ^ UInt32(bytes[index])) & 0xFF)]
            index += 1
        }
        return ~crc
    }
}
