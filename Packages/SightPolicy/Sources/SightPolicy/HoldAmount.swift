// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What is known of the bytes when a flow is held (`docs/decisions.md` #50).
public enum HoldAmount: Sendable, Hashable, Codable {
    /// Held as it started. Nothing says how much it would send, so no amount is given. **Verify** in spike S1 that a
    /// flow held here has sent nothing.
    case atStart

    /// Held after it was let through: what had already left, and what it tried to send when it was held.
    case midFlow(alreadySent: UInt64, attempted: Observed<UInt64>)

    /// Whether the flow was held before any of its data left: at its start, or later with nothing sent yet. Only then
    /// may anything say so.
    public var isBeforeAnyData: Bool {
        alreadySent == 0
    }

    /// What had left when the flow was held.
    var alreadySent: UInt64 {
        guard case let .midFlow(alreadySent, _) = self else { return 0 }
        return alreadySent
    }

    /// What the flow tried to send, or `nil` if that is not known.
    var attempted: UInt64? {
        guard case let .midFlow(_, .known(attempted)) = self else { return nil }
        return attempted
    }
}
