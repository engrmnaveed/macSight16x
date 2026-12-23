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

    /// Whether the flow is another person's on this Mac: their login's, and in no session of anybody else's. Such a
    /// flow is never held, asked about or recorded here (`docs/decisions.md` #62 a).
    ///
    /// It is not "runs as another user": root and the accounts that belong to macOS are no person's, and what `sudo`
    /// starts inside the person's own session is the person's. False wherever any of it is not known. One rule tells
    /// it, where a flow's key is made (M3-02); the holds only read it.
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

    /// What an answer to the hold can change in the policy.
    var reach: HoldReach {
        HoldReach(actor: key.actor, destination: key.destination, reason: reason)
    }

    /// Whether where it goes may be stored. Never for a browser, unless it runs inside an agent's or a bot's session,
    /// whose activity it then is; and never for another person's program. An entry the person adds for one of those is
    /// kept all the same, as their rule, and the prompt says so (policy-engine §6).
    public var keepsPlace: Bool {
        guard !isOtherAccount else { return false }
        if case .session = key.actor {
            return true
        }
        return !isBrowser
    }

    /// The port it reaches, or `nil` if that is not known. The far port of an inbound flow says nothing of what it
    /// reached.
    var port: UInt16? {
        key.destination.direction == .known(.inbound) ? nil : key.destination.port
    }
}
