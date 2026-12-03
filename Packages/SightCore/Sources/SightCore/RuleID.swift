// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies a rule the person or a scope set.
public struct RuleID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a rule identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
