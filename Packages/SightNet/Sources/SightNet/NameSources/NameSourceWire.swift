// SPDX-License-Identifier: Apache-2.0

/// Reads big-endian numbers from bytes Sight did not write, checking what is left before every read.
///
/// `offset` is always between 0 and the span's count. Each read checks that enough bytes are left, throws the
/// failure it is given if not, and otherwise moves `offset` past what it read. No read or sum here can trap: the
/// span's count and the offset are both at most the input's size, far from `Int`'s limits.
enum NameSourceWire {
    static func uint8<Failure: Error>(
        _ bytes: Span<UInt8>,
        _ offset: inout Int,
        or failure: Failure
    ) throws(Failure) -> Int {
        guard bytes.count - offset >= 1 else { throw failure }
        defer { offset += 1 }
        return Int(bytes[offset])
    }

    static func uint16<Failure: Error>(
        _ bytes: Span<UInt8>,
        _ offset: inout Int,
        or failure: Failure
    ) throws(Failure) -> Int {
        guard bytes.count - offset >= 2 else { throw failure }
        defer { offset += 2 }
        return Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
    }

    static func uint32<Failure: Error>(
        _ bytes: Span<UInt8>,
        _ offset: inout Int,
        or failure: Failure
    ) throws(Failure) -> UInt32 {
        guard bytes.count - offset >= 4 else { throw failure }
        defer { offset += 4 }
        return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }

    /// Where the next `count` bytes are, with `offset` moved past them.
    static func range<Failure: Error>(
        _ count: Int,
        _ bytes: Span<UInt8>,
        _ offset: inout Int,
        or failure: Failure
    ) throws(Failure) -> Range<Int> {
        guard count >= 0, bytes.count - offset >= count else { throw failure }
        defer { offset += count }
        return offset ..< offset + count
    }

    /// Moves `offset` past the next `count` bytes.
    static func skip<Failure: Error>(
        _ count: Int,
        _ bytes: Span<UInt8>,
        _ offset: inout Int,
        or failure: Failure
    ) throws(Failure) {
        guard count >= 0, bytes.count - offset >= count else { throw failure }
        offset += count
    }

    /// The bytes as text, one character for each. Only called on bytes already checked to be ASCII.
    static func text(_ bytes: [UInt8]) -> String {
        var text = String()
        text.unicodeScalars.append(contentsOf: bytes.map { Unicode.Scalar($0) })
        return text
    }
}
