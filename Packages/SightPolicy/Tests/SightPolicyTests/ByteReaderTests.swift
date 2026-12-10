// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy
import Testing

/// The bounds-checked reader the decoder reads through, and the table's CRC-32.
@Suite("Byte reader and checksum")
struct ByteReaderTests {
    static let bytes: [UInt8] = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0xFF, 0x80]

    @Test func `numbers are read little-endian, and words in network order`() throws {
        let reader = ByteReader(Self.bytes)
        #expect(try reader.u8(0) == 1)
        #expect(try reader.u16(0) == 0x0201)
        #expect(try reader.u32(0) == 0x0403_0201)
        #expect(try reader.u64(0) == 0x0807_0605_0403_0201)
        #expect(try reader.i16(8) == Int16(bitPattern: 0x80FF))
        #expect(try reader.i32(6) == Int32(bitPattern: 0x80FF_0807))
        #expect(try reader.bigEndian(0, 4) == 0x0102_0304)
        #expect(try reader.array(8, 2) == [0xFF, 0x80])
        #expect(try reader.isZero(0, 0))
        #expect(try !reader.isZero(0, 1))
    }

    @Test func `a read that would leave the bytes throws, at either end and at the limits of Int`() {
        let reader = ByteReader(Self.bytes)
        let count = Self.bytes.count
        #expect(throws: TableRefusal.truncated) { try reader.u8(count) }
        #expect(throws: TableRefusal.truncated) { try reader.u16(count - 1) }
        #expect(throws: TableRefusal.truncated) { try reader.u32(count - 3) }
        #expect(throws: TableRefusal.truncated) { try reader.u64(count - 7) }
        #expect(throws: TableRefusal.truncated) { try reader.u8(-1) }
        #expect(throws: TableRefusal.truncated) { try reader.u64(Int.max) }
        #expect(throws: TableRefusal.truncated) { try reader.u64(Int.min) }
        #expect(throws: TableRefusal.truncated) { try reader.array(1, Int.max) }
        #expect(throws: TableRefusal.truncated) { try reader.array(Int.max, 1) }
        #expect(throws: TableRefusal.truncated) { try reader.array(0, -1) }
        #expect(throws: TableRefusal.truncated) { try reader.isZero(count, 1) }
        #expect(throws: TableRefusal.truncated) { try reader.bigEndian(0, 9) }
        #expect(throws: TableRefusal.truncated) { try reader.bigEndian(0, 0) }
        #expect(throws: TableRefusal.truncated) { try ByteReader([]).u8(0) }
        #expect(reader.holds(count, 0))
        #expect(!reader.holds(count, 1))
    }

    @Test func `the checksum is the IEEE CRC-32`() {
        #expect(TableChecksum.crc32(Array("123456789".utf8), from: 0) == 0xCBF4_3926)
        #expect(TableChecksum.crc32([], from: 0) == 0)
        #expect(TableChecksum.crc32(Array("abc123456789".utf8), from: 3) == 0xCBF4_3926)
        #expect(TableChecksum.crc32([1, 2, 3], from: 5) == 0)
        var random = TableRandom(seed: 7)
        for _ in 0 ..< 50 {
            let bytes = (0 ..< random.below(300)).map { _ in UInt8(truncatingIfNeeded: random.next()) }
            #expect(TableChecksum.crc32(bytes, from: 0) == Patch.crc32(bytes))
        }
    }
}
