// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Identifies a destination: a service or address something on this Mac talked to.
public struct DestinationID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a destination identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
