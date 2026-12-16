// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// How a hold stands or ended, with when and after how long: what B10's Decision section says of it ("by you at
/// 09:40:31, after Sight held it for 24 s").
///
/// `HoldFacts` says how a connection's hold stands; this adds the two times the detail says. Neither is invented: a
/// time or a length that is not known is `Observed`, and the words leave it out. A hold that still waits has not ended,
/// so the words say no time and no length of it. It is not `Codable`.
public struct HoldAnswer: Sendable, Equatable {
    /// How the hold stands or ended.
    public let outcome: HoldFacts.Outcome

    /// When the hold ended, or why Sight has no time. Not read while the hold waits.
    public let endedAt: Observed<Date>

    /// How long Sight held the connection, or why it has no length. Not read while the hold waits.
    public let heldFor: Observed<Duration>

    /// Makes the answer to a hold, or refuses a length of time below zero.
    public init(
        outcome: HoldFacts.Outcome,
        endedAt: Observed<Date>,
        heldFor: Observed<Duration>
    ) throws(DecisionRefusal) {
        if case let .known(length) = heldFor, length < .zero {
            throw .durationNegative
        }
        self.outcome = outcome
        self.endedAt = endedAt
        self.heldFor = heldFor
    }
}

extension HoldAnswer: PlaceholderPrinting {
    /// A fixed placeholder. The times are never printed.
    public static let placeholder = "<hold answer>"
}
