// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// What the policy decided about one connection and why: the input of the 16× detail (`DecisionDetail`).
///
/// Its facts are the evaluator's: the verdict, the reason code, the signals; and the hold's answer and the provider's
/// `canEnforce`, joined by the adapter that makes it. Optional means there is none: no reason given, no hold, no
/// enclosing agent. A fact that may not be known is `Observed`, never a default: whether the filter could hold or stop
/// connections (`canEnforce`) is, for a record made where it was not kept.
///
/// The parts must agree with each other, and `init` refuses any that do not (`DecisionRefusal`): the answer to a hold
/// goes with a hold, and with a provider that can hold; the enclosing agent goes with the reason that names it, and is
/// an agent or a bot, the only actors with sessions.
///
/// It is not `Codable`: it is made again from each ticket's own records and is neither stored nor sent. Printing it
/// gives a placeholder, since it holds an actor's name.
public struct DecisionFacts: Sendable, Equatable {
    /// What the policy did with the connection (policy-engine §1).
    public let verdict: Verdict

    /// Why, or `nil` when the reason is not given.
    public let reason: ReasonCode?

    /// The enclosing agent whose session gave the stricter verdict, when the reason is that and the agent is known.
    public let outer: Subject?

    /// What the connection's actor is, for the words that name the kind ("this agent").
    public let actor: Subject.Kind

    /// What was noticed, in any order: the detail puts them in order.
    public let signals: [DecisionSignal]

    /// How the hold stands or ended, or `nil` when the connection was not held or the hold's facts are not given.
    public let hold: HoldAnswer?

    /// Whether the provider could hold or stop a connection (`ProviderCapabilities.canEnforce`), or why not known.
    public let canEnforce: Observed<Bool>

    /// Makes a decision, or refuses parts that contradict each other.
    public init(
        verdict: Verdict,
        reason: ReasonCode?,
        outer: Subject?,
        actor: Subject.Kind,
        signals: [DecisionSignal],
        hold: HoldAnswer?,
        canEnforce: Observed<Bool>
    ) throws(DecisionRefusal) {
        if hold != nil {
            guard verdict == .hold else { throw .holdForAnotherVerdict }
            guard canEnforce != .known(false) else { throw .holdWithoutEnforcement }
        }
        if let outer {
            guard reason == .outerSession else { throw .outerWithoutOuterSessionReason }
            guard outer.kind == .agent || outer.kind == .bot else { throw .outerNotAnAgentOrBot }
        }
        self.verdict = verdict
        self.reason = reason
        self.outer = outer
        self.actor = actor
        self.signals = signals
        self.hold = hold
        self.canEnforce = canEnforce
    }
}

extension DecisionFacts: PlaceholderPrinting {
    /// A fixed placeholder. The enclosing agent's name is never printed.
    public static let placeholder = "<decision>"
}
