// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies one connection. The provider that first reports the connection makes the identifier.
public struct ConnectionID: RawRepresentable, Sendable, Hashable {
    public let rawValue: UUID

    /// Wraps a raw value as a connection identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

extension ConnectionID: Codable {
    /// Decodes the identifier from its raw value alone.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(rawValue: container.decode(UUID.self))
    }

    /// Encodes the identifier as its raw value alone, with no key around it.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
