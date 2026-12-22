// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What may be stored or journaled about a held flow. It is made only from a `HeldFlow`, and for a browser it has no
/// place for where the flow went.
public struct HoldRecord: Sendable, Equatable, Codable {
    /// Where the flow went and the rule that held it. The two are kept or left out together: a rule on one host,
    /// stored beside the program's name, says where it connected.
    public enum Place: Sendable, Equatable, Codable {
        /// The destination, and the rule that held the flow, or `nil` if none did.
        case kept(FlowDestination, rule: RuleID?)
        /// Not kept: the program is a browser (`docs/decisions.md` #98). One that runs inside an agent's or a bot's
        /// session is that session's activity, and is kept like any other program. No record is made of another
        /// person's program; if one were, this would be its place.
        case notKept

        init(_ held: HeldFlow) {
            self = held.keepsPlace ? .kept(held.key.destination, rule: held.rule) : .notKept
        }

        /// The destination, or `nil` if it was not kept.
        var destination: FlowDestination? {
            switch self {
            case let .kept(destination, _): destination
            case .notKept: nil
            }
        }
    }

    /// Who opened the flow.
    public let actor: FlowActor

    /// The process that opened it.
    public let process: Observed<ProcessKey>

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
        place = Place(held)
        reason = held.reason
        amount = held.amount
        paused = held.paused
    }

    /// What a later answer can change in the policy, or `nil` if where the flow went was not kept.
    var reach: HoldReach? {
        place.destination.map { HoldReach(actor: actor, destination: $0, reason: reason) }
    }
}
