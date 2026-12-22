// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Identifies one item of the review queue.
public struct ReviewItemID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a review item identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
