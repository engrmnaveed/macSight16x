// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What is known of a hold: which one, how much the connection tried to send, and how it ended or whether it waits.
///
/// A connection that has no hold has no `HoldFacts`; one that has a hold and whose amount is not known has
/// `attempted` unknown, never zero. It is not `Codable`: it is made again from the policy engine's own records.
public struct HoldFacts: Sendable, Equatable {
    /// How a hold stands or ended (policy-engine §6; copy guide §5, "The hold choices").
    public enum Outcome: Sendable, Hashable, CaseIterable {
        /// Waiting for the person's answer.
        case waiting
        /// The person chose Keep stopped.
        case keptStoppedByYou
        /// Nobody answered in time, and the default for the actor stopped it.
        case stoppedAtTimeout
        /// The person chose Allow once.
        case allowedOnce
        /// The person chose Allow for this session.
        case allowedForSession
        /// The person chose Add to scope.
        case addedToScope
    }

    /// Which hold.
    public let id: HoldID

    /// How many bytes the connection tried to send when it was held, or why Sight does not know.
    public let attempted: Observed<UInt64>

    /// Whether the hold waits, and if not how it ended.
    public let outcome: Outcome

    /// Makes the facts of a hold.
    public init(id: HoldID, attempted: Observed<UInt64>, outcome: Outcome) {
        self.id = id
        self.attempted = attempted
        self.outcome = outcome
    }
}
