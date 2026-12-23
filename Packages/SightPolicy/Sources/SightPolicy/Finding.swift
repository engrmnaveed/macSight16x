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

    /// Whether this, an outer session's finding, gives a flow's own verdict once more and would go on giving it after
    /// the person changed what the flow's own rests on. The outer session is then the one to name.
    ///
    /// Not so for a pass, which nobody has to change; nor where the person's own command stops the flow, a pause or a
    /// Stop rule, which is the reason to give; nor where both rest on one limit of the same actor, which changes for
    /// both at once.
    func stillHolds(besides own: Finding, isSameActor: Bool) -> Bool {
        guard verdict == own.verdict, verdict != .pass else { return false }
        return switch own.reason {
        case .pausedActor, .pausedAllAgents: false
        case .rule where verdict == .stop: false
        default: !isSameActor || self != own
        }
    }
}
