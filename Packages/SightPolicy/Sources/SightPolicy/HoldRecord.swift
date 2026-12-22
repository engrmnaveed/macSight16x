// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What may be stored or journaled about a held flow. It is made only from a `HeldFlow`. For a browser it has no place
/// for where the flow went, and for another account's program none for a name.
public struct HoldRecord: Sendable, Equatable, Codable {
    /// Where the flow went and the rule that held it. A name and the rule are kept or left out together: a rule on one
    /// host, stored beside the program's name, says where it connected.
    public enum Place: Sendable, Equatable, Codable {
        /// The destination, and the rule that held the flow, or `nil` if none did.
        case kept(FlowDestination, rule: RuleID?)
        /// The destination without its names: the program runs as another account (`docs/decisions.md` #62 a).
        case withoutName(FlowDestination)
        /// Not kept: the program is a browser (`docs/decisions.md` #98). One that runs inside an agent's or a bot's
        /// session is that session's activity, and is kept like any other program.
        case notKept

        init(_ held: HeldFlow) {
            let isInSession = if case .session = held.key.actor {
                true
            } else {
                false
            }
            let destination = held.key.destination
            if held.isBrowser, !isInSession {
                self = .notKept
            } else if held.isOtherAccount {
                self = .withoutName(FlowDestination(
                    names: [], remote: destination.remote, direction: destination.direction
                ))
            } else {
                self = .kept(destination, rule: held.rule)
            }
        }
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
        place = Place(held)
        reason = held.reason
        amount = held.amount
        paused = held.paused
    }

    /// What a later answer can change in the policy, or `nil` if where the flow went was not kept.
    var reach: HoldReach? {
        switch place {
        case let .kept(destination, _), let .withoutName(destination):
            HoldReach(actor: actor, destination: destination, reason: reason)
        case .notKept: nil
        }
    }
}
