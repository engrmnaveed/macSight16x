// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Identifies a time-boxed grant.
public struct GrantID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a grant identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
