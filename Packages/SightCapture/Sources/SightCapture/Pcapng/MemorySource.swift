// SPDX-License-Identifier: Apache-2.0

/// Bytes already in memory.
struct MemorySource: ByteSource {
    private let bytes: [UInt8]
    private(set) var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    var remaining: Int {
        bytes.count - position
    }

    mutating func read(_ count: Int, appendingTo buffer: inout [UInt8]) throws(PcapngReadError) {
        guard count >= 0, count <= remaining else { throw .truncated }
        buffer.append(contentsOf: bytes[position ..< position + count])
        position += count
    }

    mutating func readWord() throws(PcapngReadError) -> UInt32 {
        guard remaining >= 4 else { throw .truncated }
        defer { position += 4 }
        return UInt32(truncatingIfNeeded: PcapngByteOrder.bigEndian.load(bytes, at: position, width: 4))
    }

    mutating func skip(_ count: Int) throws(PcapngReadError) {
        guard count >= 0, count <= remaining else { throw .truncated }
        position += count
    }

    /// Nothing to do: the bytes are the caller's, and the reader never copied them.
    mutating func clear(from _: Int, count _: Int?) {}

    /// Nothing to do: the bytes are the caller's, and the reader never copied them.
    mutating func clearAll() {}
}
