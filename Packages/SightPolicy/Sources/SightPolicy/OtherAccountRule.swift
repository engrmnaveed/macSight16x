// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Whether a flow is another account's, so that Sight only shows it and no limit applies to it (`docs/decisions.md`
/// #62 a, policy-engine §2). Whoever makes a `FlowKey` asks this for `isOtherAccount`; the evaluator only reads it.
public enum OtherAccountRule {
    /// Whether a flow is another account's: its program belongs to another person's login, and so did the program that
    /// started every session it is in.
    ///
    /// `sessions` are the accounts of the processes that started those sessions: the flow's own session and each one
    /// around it, or none for a program in no session. `sessionsAreAllKnown` says whether that is all of them.
    ///
    /// Everything not known answers no. So a program cannot get out of its limits by hiding a fact, by becoming root,
    /// or by running a command as another account from inside a session of the person's, even one that claims another
    /// login for itself, which takes administrator rights.
    public static func isOtherAccount(
        _ program: AccountKind,
        sessions: [AccountKind],
        sessionsAreAllKnown: Bool
    ) -> Bool {
        program == .anotherLogin && sessionsAreAllKnown && sessions.allSatisfy { $0 == .anotherLogin }
    }
}
