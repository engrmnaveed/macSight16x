// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies an actor: an app, agent, bot or the system.
public struct ActorID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as an actor identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
