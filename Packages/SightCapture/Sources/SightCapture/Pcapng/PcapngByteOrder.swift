// SPDX-License-Identifier: Apache-2.0

/// The order of the bytes in every number of a pcapng section, as its section header states it.
///
/// Each section of a file has its own. Addresses are written byte by byte and are the same in either order.
public enum PcapngByteOrder: String, Sendable, Hashable, Codable, CaseIterable {
    /// Least significant byte first.
    case littleEndian
    /// Most significant byte first.
    case bigEndian
}

extension PcapngByteOrder {
    /// The number every section header holds after its length, written in the section's byte order.
    static let magic: UInt32 = 0x1A2B_3C4D

    /// The byte order whose magic number these four bytes are, if they are either. `word` is the bytes as a number
    /// whose most significant byte came first, as `ByteSource.readWord` gives them.
    init?(magicWord word: UInt32) {
        guard let order = Self.allCases.first(where: { $0.number(ofWord: word) == Self.magic }) else { return nil }
        self = order
    }

    /// The number that four bytes hold in this byte order, given as a number whose most significant byte came first.
    func number(ofWord word: UInt32) -> UInt32 {
        self == .bigEndian ? word : word.byteSwapped
    }

    /// The unsigned number `width` bytes wide that starts at `index`. The caller has checked that the bytes are
    /// there; an array or a slice of one is indexed the same way.
    func load<Bytes: RandomAccessCollection<UInt8>>(_ bytes: Bytes, at index: Int, width: Int) -> UInt64
        where Bytes.Index == Int
    {
        var value: UInt64 = 0
        switch self {
        case .bigEndian:
            for offset in 0 ..< width {
                value = value << 8 | UInt64(bytes[index + offset])
            }
        case .littleEndian:
            for offset in (0 ..< width).reversed() {
                value = value << 8 | UInt64(bytes[index + offset])
            }
        }
        return value
    }

    /// Appends the low `width` bytes of `value` in this byte order.
    func append(_ value: UInt64, width: Int, to output: inout [UInt8]) {
        switch self {
        case .bigEndian:
            for byte in (0 ..< width).reversed() {
                output.append(UInt8(truncatingIfNeeded: value >> UInt64(byte * 8)))
            }
        case .littleEndian:
            for byte in 0 ..< width {
                output.append(UInt8(truncatingIfNeeded: value >> UInt64(byte * 8)))
            }
        }
    }

    /// Writes the low four bytes of `value` in this byte order over the bytes at `index`.
    func replace(_ value: UInt32, at index: Int, in output: inout [UInt8]) {
        for byte in 0 ..< 4 {
            let shift = self == .bigEndian ? (3 - byte) * 8 : byte * 8
            output[index + byte] = UInt8(truncatingIfNeeded: value >> UInt32(shift))
        }
    }
}
