// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// One flow the evaluator answered Hold for: who, where, why, how much is known of its bytes and when it was paused.
///
/// While it is held, its actor and its destination do not change: a name or a session learned later is not applied to
/// it until the hold has ended, so a hold has one actor, one session and one destination (policy-engine §6).
///
/// It travels from the filter to the app and is shown there. It is never stored or journaled, since it can name where a
/// browser connected (`docs/decisions.md` #98); `HoldRecord` is what may be.
public struct HeldFlow: Sendable, Equatable, Codable {
    /// The flow.
    public let flow: ConnectionID

    /// What the evaluator read about it: the actor, the destination and the protocol.
    public let key: FlowKey

    /// The process that opened it. It tells apart programs that nothing else names.
    public let process: Observed<ProcessKey>

    /// Whether the program runs as another account on this Mac. False when that cannot be told.
    public let isOtherAccount: Bool

    /// Whether the program is a browser, by the app's list of browsers.
    public let isBrowser: Bool

    /// Why it was held.
    public let reason: ReasonCode

    /// The rule that held it, or `nil` if none did.
    public let rule: RuleID?

    /// What is known of its bytes.
    public let amount: HoldAmount

    /// When it was paused.
    public let paused: HoldMoment

    /// Makes a held flow.
    public init(
        flow: ConnectionID,
        key: FlowKey,
        process: Observed<ProcessKey>,
        isOtherAccount: Bool,
        isBrowser: Bool,
        reason: ReasonCode,
        rule: RuleID?,
        amount: HoldAmount,
        paused: HoldMoment
    ) {
        self.flow = flow
        self.key = key
        self.process = process
        self.isOtherAccount = isOtherAccount
        self.isBrowser = isBrowser
        self.reason = reason
        self.rule = rule
        self.amount = amount
        self.paused = paused
    }

    /// Whether where it went may be stored. A browser's destinations never are, unless the browser runs inside an
    /// agent's or a bot's session, whose activity is kept like any other (`docs/decisions.md` #98).
    public var isDestinationKept: Bool {
        if case .session = key.actor {
            true
        } else {
            !isBrowser
        }
    }

    /// What an answer to the hold can change in the policy.
    var reach: HoldReach {
        HoldReach(actor: key.actor, destination: key.destination, reason: reason)
    }
}
