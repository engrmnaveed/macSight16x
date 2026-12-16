// SPDX-License-Identifier: Apache-2.0

/// Appends little-endian numbers and runs of bytes, for the table's encoder. Addresses and identifiers are appended
/// most significant byte first, as they are written on the network.
struct ByteWriter {
    private(set) var bytes: [UInt8] = []

    init(capacity: Int) {
        bytes.reserveCapacity(capacity)
    }

    mutating func u8(_ value: UInt8) {
        bytes.append(value)
    }

    mutating func u16(_ value: UInt16) {
        unsigned(UInt64(value), 2)
    }

    mutating func u32(_ value: UInt32) {
        unsigned(UInt64(value), 4)
    }

    mutating func u64(_ value: UInt64) {
        unsigned(value, 8)
    }

    mutating func i16(_ value: Int16) {
        u16(UInt16(bitPattern: value))
    }

    mutating func i32(_ value: Int32) {
        u32(UInt32(bitPattern: value))
    }

    mutating func i64(_ value: Int64) {
        u64(UInt64(bitPattern: value))
    }

    mutating func zeros(_ count: Int) {
        bytes.append(contentsOf: repeatElement(0, count: count))
    }

    mutating func append(_ run: some Sequence<UInt8>) {
        bytes.append(contentsOf: run)
    }

    /// A word of `width` bytes, most significant first.
    mutating func bigEndian(_ value: UInt64, _ width: Int) {
        var shift = (width - 1) * 8
        while shift >= 0 {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            shift -= 8
        }
    }

    /// Writes a little-endian `UInt32` over four bytes already written.
    mutating func patch(_ value: UInt32, at offset: Int) {
        for index in 0 ..< 4 {
            bytes[offset + index] = UInt8(truncatingIfNeeded: value >> UInt32(index * 8))
        }
    }

    private mutating func unsigned(_ value: UInt64, _ width: Int) {
        for index in 0 ..< width {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(index * 8)))
        }
    }
}
