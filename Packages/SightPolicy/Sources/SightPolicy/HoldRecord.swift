// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What may be stored or journaled about a held flow. It is made only from a `HeldFlow`, and for a browser it has no
/// place for where the flow went or which rule held it.
public struct HoldRecord: Sendable, Equatable, Codable {
    /// Where the flow went and the rule that held it. They are kept or left out together: a rule on one host, stored
    /// beside a browser's name, says where the browser connected.
    public enum Place: Sendable, Equatable, Codable {
        /// The destination, and the rule that held the flow, or `nil` if none did.
        case kept(FlowDestination, rule: RuleID?)
        /// Not kept: the program is a browser outside any agent's session (`docs/decisions.md` #98).
        case notKept
    }

    /// Who opened the flow.
    public let actor: FlowActor

    /// The process that opened it.
    public let process: Observed<ProcessKey>

    /// Whether the program runs as another account on this Mac. False when that cannot be told.
    public let isOtherAccount: Bool

    /// Where it went, if that may be kept.
    public let place: Place

    /// Why it was held.
    public let reason: ReasonCode

    /// What is known of its bytes.
    public let amount: HoldAmount

    /// When it was paused.
    public let paused: HoldMoment

    /// Makes the record of a held flow, leaving out what may not be kept.
    public init(_ held: HeldFlow) {
        actor = held.key.actor
        process = held.process
        isOtherAccount = held.isOtherAccount
        place = held.isDestinationKept ? .kept(held.key.destination, rule: held.rule) : .notKept
        reason = held.reason
        amount = held.amount
        paused = held.paused
    }

    /// What a later answer can change in the policy, or `nil` if where the flow went was not kept.
    var reach: HoldReach? {
        switch place {
        case let .kept(destination, _): HoldReach(actor: actor, destination: destination, reason: reason)
        case .notKept: nil
        }
    }
}
