// SPDX-License-Identifier: Apache-2.0

/// An IPv4 or IPv6 address assigned to one of the Mac's interfaces, as text.
///
/// It is private data: printing, interpolating or dumping one gives a fixed placeholder, never the address. Read
/// `text` only to show it to the person.
public struct NetworkAddress: Sendable, Codable, Hashable {
    /// The address in its usual form, such as `192.0.2.10` or `2001:db8::10`.
    public let text: String

    /// Wraps an address written as text.
    public init(_ text: String) {
        self.text = text
    }

    /// Decodes an address from its text alone.
    public init(from decoder: any Decoder) throws {
        try self.init(decoder.singleValueContainer().decode(String.self))
    }

    /// Encodes the address as its text alone.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

extension NetworkAddress: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The address is never printed.
    public var description: String {
        "<address>"
    }

    /// A fixed placeholder. The address is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping facts does not print the address.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
