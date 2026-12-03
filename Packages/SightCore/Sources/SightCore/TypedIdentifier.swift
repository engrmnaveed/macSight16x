// SPDX-License-Identifier: Apache-2.0

import Foundation

/// An identifier of one kind, so it cannot be passed where an identifier of another kind is expected.
///
/// Each kind is its own type that wraps a raw value. It codes as that raw value alone, with no
/// key around it, so stored and transmitted forms stay plain. As a dictionary key it codes as
/// the raw value's text, so a dictionary keyed by identifiers is a JSON object.
public protocol TypedIdentifier: RawRepresentable, Hashable, Codable, CodingKeyRepresentable, Sendable
    where RawValue: Hashable & Codable & Sendable
{
    /// Wraps a raw value as an identifier of this kind.
    init(rawValue: RawValue)
}

public extension TypedIdentifier {
    /// Decodes the identifier from its raw value.
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(RawValue.self))
    }

    /// Encodes the identifier as its raw value.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public extension TypedIdentifier where RawValue == UUID {
    /// Makes a new identifier that no other identifier shares.
    init() {
        self.init(rawValue: UUID())
    }

    /// The key for this identifier in a keyed container: its UUID in text form.
    var codingKey: any CodingKey {
        IdentifierCodingKey(stringValue: rawValue.uuidString)
    }

    /// Reads an identifier from a key in a keyed container, or fails if the key is not a UUID.
    init?(codingKey: some CodingKey) {
        guard let rawValue = UUID(uuidString: codingKey.stringValue) else { return nil }
        self.init(rawValue: rawValue)
    }
}

/// A coding key that holds an identifier's text.
private struct IdentifierCodingKey: CodingKey {
    let stringValue: String

    var intValue: Int? {
        nil
    }

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue _: Int) {
        nil
    }
}
