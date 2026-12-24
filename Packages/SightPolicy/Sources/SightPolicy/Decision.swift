// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What becomes of a flow, and why (policy-engine §1, §2). Made by `PolicyEvaluator.decide(_:_:at:)`.
public struct Decision: Sendable, Codable, Hashable {
    /// The enclosing session whose limits gave the verdict.
    public struct Outer: Sendable, Codable, Hashable {
        /// The session.
        public let root: SessionRoot
        /// Why its verdict is what it is.
        public let reason: ReasonCode
    }

    /// What Guard would have done with a flow that Watch let through.
    public struct InGuard: Sendable, Codable, Hashable {
        /// The verdict.
        public let verdict: Verdict
        /// Why.
        public let reason: ReasonCode
    }

    /// The verdict.
    public let verdict: Verdict

    /// Why. It goes only with the verdicts `ReasonCode.possibleVerdicts` allows it.
    public let reason: ReasonCode

    /// Whether the rule or the entry that gave the verdict certainly covers the flow. Where it is false, no sentence
    /// may say that the flow went to what the rule or the entry names. It does not say why, and there are three causes:
    /// a name only the program gave is what matched; a fact is not known, of the destination or of the actor; or an
    /// entry on a category or a service met what lies beneath another's domain or block, where the name or the address
    /// itself may be certain (policy-engine §8.2).
    public let isConfirmed: Bool

    /// The rule that gave the verdict.
    public let rule: RuleID?

    /// The grant that gave the verdict.
    public let grant: GrantID?

    /// The scope that gave the verdict, or `nil` for the registry's default scope, which is not one the person made.
    public let scope: ScopeID?

    /// The setting for something new of the scope that gave the verdict, where none of its lists did.
    public let onNew: OnNew?

    /// The enclosing session that made the verdict stricter, or gives the same one by limits of its own, with the
    /// reason `ReasonCode.outerSession`. The rule, the grant and the scope are then what gave that session's verdict.
    /// Widening the scope for the flow's own session is then not enough to let such a flow through.
    public let outer: Outer?

    /// Whether the flow goes through whatever the person kept stopped before (policy-engine §6): their own rule or
    /// scope entry certainly covers it, whichever scope it may be held to, and no session around its own is held to
    /// more; or Watch lets everything through. Not so where a grant had to answer a Hold rule first (`isByGrant`).
    ///
    /// `reason` and `isConfirmed` do not tell this, since a rule that only may fit can give the reason of a flow that
    /// something else lets through. False for every flow that does not go through.
    public let outweighsKeepStopped: Bool

    /// Whether a live grant is what lets the flow through: it gives the reason, or it answered a Hold rule that only
    /// may fit, and a wider rule of the person's gives the reason beneath. Such a grant may be for another destination
    /// than the one they kept stopped, and what makes the Hold rule doubtful may be what the program says.
    let isByGrant: Bool

    /// What Guard would have done, in Watch only.
    public private(set) var inGuard: InGuard?

    /// Makes the decision a finding gives. `isPersonsWord` says whether the person's own word lets the flow through,
    /// and `isHoldGranted` whether it does so only once a live grant answered a Hold rule that only may fit.
    init(_ finding: Finding, outer: Outer? = nil, isPersonsWord: Bool = false, isHoldGranted: Bool = false) {
        verdict = finding.verdict
        reason = outer == nil ? finding.reason : .outerSession
        isConfirmed = finding.isConfirmed
        rule = finding.rule
        grant = finding.grant
        scope = finding.scope
        onNew = finding.onNew
        self.outer = outer
        let isLetThrough = isPersonsWord && !finding.verdict.isStricter(than: .note)
        outweighsKeepStopped = isLetThrough && !isHoldGranted
        isByGrant = reason == .grant || isLetThrough && isHoldGranted
    }

    /// This decision, made in Watch, with what Guard would have done.
    func watched(inGuard decision: Decision) -> Decision {
        var watched = self
        watched.inGuard = InGuard(verdict: decision.verdict, reason: decision.reason)
        return watched
    }
}
