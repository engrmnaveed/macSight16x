// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Names an agent in the registry, such as `example-agent`. It comes from the registry, never from a process.
public struct AgentKey: TypedIdentifier {
    public let rawValue: String

    /// Wraps a registry key as an agent key.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}
