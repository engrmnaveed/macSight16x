// SPDX-License-Identifier: Apache-2.0

/// Bytes from a capture file, or for one: packet data, an option's value, a kept block's body.
///
/// They are untrusted, and may be anything a packet carried. Printing, interpolating, dumping or reflecting them
/// gives only their count, never a byte, so a record that holds them can be described safely. The bytes are reached
/// only through `untrusted`.
public struct PcapngBytes: Sendable, Hashable, ExpressibleByArrayLiteral {
    /// The bytes. Untrusted.
    public let untrusted: [UInt8]

    /// Wraps bytes.
    public init(_ bytes: [UInt8]) {
        untrusted = bytes
    }

    /// Wraps the bytes of a literal.
    public init(arrayLiteral elements: UInt8...) {
        untrusted = elements
    }

    /// How many bytes there are.
    public var count: Int {
        untrusted.count
    }

    /// Whether there are none.
    public var isEmpty: Bool {
        untrusted.isEmpty
    }
}

extension PcapngBytes: Codable {
    /// Decodes an array of bytes.
    public init(from decoder: any Decoder) throws {
        untrusted = try decoder.singleValueContainer().decode([UInt8].self)
    }

    /// Encodes the bytes as an array.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(untrusted)
    }
}

extension PcapngBytes: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The count, and never a byte.
    public var description: String {
        "<\(count) bytes>"
    }

    /// The count, and never a byte.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a record does not print the bytes.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
