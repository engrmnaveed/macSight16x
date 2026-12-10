// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Identifies one hold: a connection the filter paused until the person answers or the hold times out
/// (policy-engine §6).
///
/// Connections to the same destination that join a hold share its identifier, so a sentence about the hold is one
/// line, however many connections wait. The filter's hold lifecycle (M3) makes the identifier; this is its place until
/// that code needs one to move to `SightCore`.
public struct HoldID: TypedIdentifier {
    public let rawValue: UUID

    /// Wraps a raw value as a hold identifier.
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
