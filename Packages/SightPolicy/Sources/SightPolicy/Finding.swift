// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one step of the evaluation says of a flow, with what the person can be shown about it.
struct Finding: Hashable {
    let verdict: Verdict
    let reason: ReasonCode

    /// Whether what it matched on is a confirmed match (`MatchBasis`). `Decision.isConfirmed` gives the causes.
    var isConfirmed = true

    /// The rule that gave it.
    var rule: RuleID?

    /// The grant that gave it.
    var grant: GrantID?

    /// The scope it comes from; `nil` for the registry's default, which is not one the person made.
    var scope: ScopeID?

    /// The scope's setting for something new, where the finding was reached past the scope's own lists.
    var onNew: OnNew?

    /// Whether this is the one to give, and not the other: it is stricter or, of two Holds, it alone is one the person
    /// asked for, by a rule or by Always ask. The reason decides how a hold ends that nobody was asked about, and what
    /// the prompt offers (policy-engine §2, §6), so the score's must not stand in for the person's own.
    func outweighs(_ other: Finding) -> Bool {
        guard verdict == other.verdict else { return verdict.isStricter(than: other.verdict) }
        return verdict == .hold && HoldKind(reason).isAskedFor && !HoldKind(other.reason).isAskedFor
    }

    /// The verdict, if this is the person's own word and lets the flow through (`ReasonCode.isPersonsWord`). It is
    /// asked of what a step answers, before a floor can take the answer's place.
    var personsWord: Verdict? {
        reason.isPersonsWord && !verdict.isStricter(than: .note) ? verdict : nil
    }
}
