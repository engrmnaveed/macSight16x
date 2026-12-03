// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies one event in the timeline.
public struct EventID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as an event identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
