// SPDX-License-Identifier: Apache-2.0

/// Writes bytes most significant first and remembers where each length field is, so that a test can change one.
struct ByteWriter {
    /// A length or count field: where it is, how wide, and the largest value it can hold.
    struct LengthField: CustomStringConvertible {
        var name: String
        var offset: Int
        var width: Int

        var maximum: Int {
            (1 << (8 * width)) - 1
        }

        var description: String {
            "\(name) at \(offset)"
        }
    }

    private(set) var bytes: [UInt8] = []
    private(set) var lengthFields: [LengthField] = []

    var count: Int {
        bytes.count
    }

    mutating func byte(_ value: UInt8) {
        bytes.append(value)
    }

    mutating func uint16(_ value: UInt16) {
        bytes += [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    mutating func uint32(_ value: UInt32) {
        bytes += [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    mutating func append(_ more: [UInt8]) {
        bytes += more
    }

    /// Writes a field of `width` bytes that holds `value`, and remembers it as a length field.
    mutating func length(_ name: String, width: Int, value: Int) {
        lengthFields.append(LengthField(name: name, offset: bytes.count, width: width))
        bytes += Self.encode(value, width: width)
    }

    /// Writes what `body` writes after a length field of `width` bytes that holds its length, or `stated` instead.
    mutating func prefixed(_ name: String, width: Int, stated: Int? = nil, _ body: (inout ByteWriter) -> Void) {
        let start = bytes.count
        lengthFields.append(LengthField(name: name, offset: start, width: width))
        bytes += [UInt8](repeating: 0, count: width)
        body(&self)
        let actual = bytes.count - start - width
        bytes.replaceSubrange(start ..< start + width, with: Self.encode(stated ?? actual, width: width))
    }

    /// Appends another writer's bytes and its length fields, moved to where they now are.
    mutating func append(_ other: ByteWriter) {
        let shift = bytes.count
        lengthFields += other.lengthFields.map {
            LengthField(name: $0.name, offset: $0.offset + shift, width: $0.width)
        }
        bytes += other.bytes
    }

    static func encode(_ value: Int, width: Int) -> [UInt8] {
        (0 ..< width).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }
}

extension [UInt8] {
    /// The bytes with the field at `offset`, `width` bytes wide, set to `value`.
    func setting(_ value: Int, at offset: Int, width: Int) -> [UInt8] {
        var copy = self
        copy.replaceSubrange(offset ..< offset + width, with: ByteWriter.encode(value, width: width))
        return copy
    }
}
