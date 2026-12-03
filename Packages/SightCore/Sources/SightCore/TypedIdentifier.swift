// SPDX-License-Identifier: Apache-2.0

import Foundation

/// An identifier of one kind, so it cannot be passed where an identifier of another kind is expected.
///
/// Each kind is its own type that wraps a raw value. It codes as that raw value alone, with no
/// key around it, so stored and transmitted forms stay plain.
public protocol TypedIdentifier: RawRepresentable, Hashable, Codable, Sendable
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
}
