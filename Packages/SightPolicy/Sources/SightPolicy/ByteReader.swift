// SPDX-License-Identifier: Apache-2.0

/// Reads little-endian numbers and runs of bytes at offsets in a byte array, checking every offset and length against
/// the array before it reads. A read that would fall outside throws `TableRefusal.truncated`; nothing traps, and no
/// pointer is used.
struct ByteReader {
    /// The bytes read. Untrusted.
    let bytes: [UInt8]

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The number of bytes.
    var count: Int {
        bytes.count
    }

    /// Whether `length` bytes from `offset` lie inside the bytes. Overflow cannot occur: both are checked against the
    /// count, never added first.
    func holds(_ offset: Int, _ length: Int) -> Bool {
        offset >= 0 && length >= 0 && offset <= bytes.count && length <= bytes.count - offset
    }

    func u8(_ offset: Int) throws(TableRefusal) -> UInt8 {
        guard holds(offset, 1) else { throw .truncated }
        return bytes[offset]
    }

    func u16(_ offset: Int) throws(TableRefusal) -> UInt16 {
        try UInt16(truncatingIfNeeded: unsigned(offset, 2))
    }

    func u32(_ offset: Int) throws(TableRefusal) -> UInt32 {
        try UInt32(truncatingIfNeeded: unsigned(offset, 4))
    }

    func u64(_ offset: Int) throws(TableRefusal) -> UInt64 {
        try unsigned(offset, 8)
    }

    func i16(_ offset: Int) throws(TableRefusal) -> Int16 {
        try Int16(bitPattern: u16(offset))
    }

    func i32(_ offset: Int) throws(TableRefusal) -> Int32 {
        try Int32(bitPattern: u32(offset))
    }

    func i64(_ offset: Int) throws(TableRefusal) -> Int64 {
        try Int64(bitPattern: u64(offset))
    }

    /// `length` bytes from `offset`, copied.
    func array(_ offset: Int, _ length: Int) throws(TableRefusal) -> [UInt8] {
        guard holds(offset, length) else { throw .truncated }
        return Array(bytes[offset ..< offset + length])
    }

    /// `length` bytes from `offset`, as a view of the bytes: nothing is copied.
    func slice(_ offset: Int, _ length: Int) throws(TableRefusal) -> ArraySlice<UInt8> {
        guard holds(offset, length) else { throw .truncated }
        return bytes[offset ..< offset + length]
    }

    /// A word of `width` bytes most significant first, for an address or an identifier's bytes, which are written in
    /// network order. `width` is 1 to 8.
    func bigEndian(_ offset: Int, _ width: Int) throws(TableRefusal) -> UInt64 {
        guard (1 ... 8).contains(width), holds(offset, width) else { throw .truncated }
        var value: UInt64 = 0
        for index in offset ..< offset + width {
            value = value << 8 | UInt64(bytes[index])
        }
        return value
    }

    /// Whether every byte of `length` bytes from `offset` is zero.
    func isZero(_ offset: Int, _ length: Int) throws(TableRefusal) -> Bool {
        guard holds(offset, length) else { throw .truncated }
        for index in offset ..< offset + length where bytes[index] != 0 {
            return false
        }
        return true
    }

    /// An unsigned little-endian number of `width` bytes.
    private func unsigned(_ offset: Int, _ width: Int) throws(TableRefusal) -> UInt64 {
        guard holds(offset, width) else { throw .truncated }
        var value: UInt64 = 0
        var index = offset + width
        while index > offset {
            index -= 1
            value = value << 8 | UInt64(bytes[index])
        }
        return value
    }
}
