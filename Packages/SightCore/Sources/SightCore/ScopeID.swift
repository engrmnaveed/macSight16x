// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies an actor's scope: the list of services it may reach.
public struct ScopeID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a scope identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
