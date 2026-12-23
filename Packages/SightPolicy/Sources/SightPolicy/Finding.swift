// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one step of the evaluation says of a flow, with what the person can be shown about it.
struct Finding: Hashable {
    let verdict: Verdict
    let reason: ReasonCode

    /// Whether it rests only on what is known and tied to the address. False where it matched on something the program
    /// claimed or on a fact nobody gave.
    var isConfirmed = true

    /// The rule that gave it.
    var rule: RuleID?

    /// The grant that gave it.
    var grant: GrantID?

    /// The scope it comes from; `nil` for the registry's default, which is not one the person made.
    var scope: ScopeID?

    /// The scope's setting for something new, where the finding was reached past the scope's own lists.
    var onNew: OnNew?
}
