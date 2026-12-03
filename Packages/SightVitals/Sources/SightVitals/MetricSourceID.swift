// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Names a source of vitals, such as the CPU source or one sensor source.
///
/// The name is our own constant, never text read from the system.
public struct MetricSourceID: TypedIdentifier {
    /// The name, such as `cpu`.
    public let rawValue: String

    /// Wraps a name.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The key for this identifier in a keyed container: its name.
    public var codingKey: any CodingKey {
        IdentifierCodingKey(stringValue: rawValue)
    }

    /// Reads an identifier from a key in a keyed container.
    public init?(codingKey: some CodingKey) {
        self.init(rawValue: codingKey.stringValue)
    }
}
