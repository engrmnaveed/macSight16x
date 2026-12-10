// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Identifies a project an agent works in, for a per-project scope (SCP-3). The caller supplies it; it stands in for
/// the project identity of M2-06. The policy never holds the project's path.
public struct ProjectID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a project identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
