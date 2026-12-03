// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Identifies one connection. The provider that first reports the connection makes the identifier.
public struct ConnectionID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a connection identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
