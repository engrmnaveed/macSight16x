// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies one session of an agent's work, from start to end.
public struct SessionID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a session identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
