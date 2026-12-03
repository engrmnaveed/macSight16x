// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Names what a metric measures, such as CPU usage or one fan's speed.
///
/// The name is our own constant, never text read from the system: which interface, volume or sensor a reading is
/// for goes in the metric's `MetricInstance`. The source that defines a name documents its unit, and for a state,
/// what each number means.
public struct MetricName: TypedIdentifier {
    /// The name, such as `cpu.usage`.
    public let rawValue: String

    /// Wraps a name.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The key for this name in a keyed container: its text.
    public var codingKey: any CodingKey {
        IdentifierCodingKey(stringValue: rawValue)
    }

    /// Reads a name from a key in a keyed container.
    public init?(codingKey: some CodingKey) {
        self.init(rawValue: codingKey.stringValue)
    }
}
