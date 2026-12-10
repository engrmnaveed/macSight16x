// SPDX-License-Identifier: Apache-2.0

/// Names a service of the destination knowledge base, such as `example-code-host`. A scope entry for a service means
/// its domains and address ranges; the compiler expands it.
public struct ServiceKey: Sendable, Hashable, Codable {
    /// The key: 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`.
    public let rawValue: String

    /// Reads a key, refusing any text that is not one.
    public init(_ text: String) throws(ModelRefusal) {
        guard PolicyText.isKey(text) else { throw .keyNotAllowed }
        rawValue = text
    }

    /// Compares the keys byte for byte.
    public static func == (lhs: ServiceKey, rhs: ServiceKey) -> Bool {
        PolicyText.same(lhs.rawValue, rhs.rawValue)
    }

    /// Hashes the key's bytes.
    public func hash(into hasher: inout Hasher) {
        PolicyText.hash(rawValue, into: &hasher)
    }

    /// Decodes a key from its text, refusing text that is not one.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(container.decode(String.self))
    }

    /// Encodes the key as its text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
