// SPDX-License-Identifier: Apache-2.0

/// Reads numbers and bytes from one stretch of a block, in its section's byte order, never past the stretch's end.
///
/// The parsers check each length themselves, with the reason that fits, before they read. The cursor checks again
/// and fails with `whenShort`, so a missed check is a refusal and never a read out of bounds.
struct BlockCursor {
    private let bytes: [UInt8]
    let order: PcapngByteOrder
    /// The index of the next byte to read.
    private(set) var index: Int
    /// The index just past the stretch.
    let end: Int
    /// The refusal for reading past `end`.
    let whenShort: PcapngReadError
    /// How many bytes longer the whole block could be and still be within `PcapngLimits.blockBytes`.
    let room: Int

    /// A cursor over `bytes[start ..< end]`, which must be within `bytes`.
    init(
        _ bytes: [UInt8],
        from start: Int,
        to end: Int,
        order: PcapngByteOrder,
        whenShort: PcapngReadError,
        room: Int = 0
    ) {
        self.bytes = bytes
        self.order = order
        index = max(0, min(start, bytes.count))
        self.end = max(index, min(end, bytes.count))
        self.whenShort = whenShort
        self.room = room
    }

    /// How many bytes are left in the stretch.
    var remaining: Int {
        end - index
    }

    mutating func uint8() throws(PcapngReadError) -> UInt8 {
        try UInt8(truncatingIfNeeded: number(width: 1))
    }

    mutating func uint16() throws(PcapngReadError) -> UInt16 {
        try UInt16(truncatingIfNeeded: number(width: 2))
    }

    mutating func uint32() throws(PcapngReadError) -> UInt32 {
        try UInt32(truncatingIfNeeded: number(width: 4))
    }

    mutating func uint64() throws(PcapngReadError) -> UInt64 {
        try number(width: 8)
    }

    /// The next `count` bytes.
    mutating func bytes(_ count: Int) throws(PcapngReadError) -> ArraySlice<UInt8> {
        guard count >= 0, count <= remaining else { throw whenShort }
        defer { index += count }
        return bytes[index ..< index + count]
    }

    /// A cursor over the next `count` bytes, which fails with `whenShort` past them, and moves this one past them.
    mutating func cursor(_ count: Int, whenShort: PcapngReadError) throws(PcapngReadError) -> BlockCursor {
        guard count >= 0, count <= remaining else { throw self.whenShort }
        defer { index += count }
        return BlockCursor(bytes, from: index, to: index + count, order: order, whenShort: whenShort, room: room)
    }

    /// Moves past the next `count` bytes.
    mutating func skip(_ count: Int) throws(PcapngReadError) {
        guard count >= 0, count <= remaining else { throw whenShort }
        index += count
    }

    /// The bytes left in the stretch.
    var rest: ArraySlice<UInt8> {
        bytes[index ..< end]
    }

    private mutating func number(width: Int) throws(PcapngReadError) -> UInt64 {
        guard width <= remaining else { throw whenShort }
        defer { index += width }
        return order.load(bytes, at: index, width: width)
    }
}
