// SPDX-License-Identifier: Apache-2.0

/// A policy that passed the checks made where the app saves one, and the only policy `PolicyCompiler` compiles for
/// anyone outside this package.
///
/// To change the policy, change a `Policy`, admit it, compile it, and only then store it and send the table: a refusal
/// at either step then comes before anything is stored, and the policy in force stays as it was. The table's bytes are
/// stored in the same step as the policy, for the backstop to start from (`DecisionTable.replacingPauses`). It is not
/// `Codable`: a policy read from storage or imported is admitted again, since its bytes may have been written by
/// anything.
///
/// It means that the policy is within its shares of every section of the decision table, of the table's string pool and
/// of its 4 MiB (`TableBudget`, `TablePoolBudget`). The table then has room for the policy and every pause beside any
/// knowledge base and any registry their readers accept, now and after an update of either. The pauses have shares of
/// their own: pausing one more actor is never refused because the scopes, rules or grants are large, and pausing every
/// agent at once is never refused. No agent has more scopes or entries than the longest decision was measured with:
/// where a flow's project is not known, a decision goes through every scope of its agent (policy-engine §8.6).
///
/// It does not mean that every entry is in force: one that lets flows through on a domain a newer suffix list calls a
/// public suffix is left out of the table (`PolicyCompiler.entriesOnPublicSuffixes(in:)`). `PolicyCompiler`, which has
/// the list, refuses a new entry on one (`admit(_:changedFrom:)`).
public struct AdmittedPolicy: Sendable, Hashable {
    /// The policy. It cannot be set: a policy changed after it was admitted would be compiled without the checks.
    public let policy: Policy

    /// Admits a policy, or refuses it with the first of these that is so:
    /// - two scopes, two rules or two grants have one identifier; one actor has two scopes for one project, or two
    ///   default scopes; or a scope names a project and its owner is not an agent;
    /// - more than `TableBudget.pausedActors` actors are paused one by one (`tooManyPausedActors`), or they cost the
    ///   string pool more than `TablePoolBudget.pausesBytes` (`pausesTooCostlyForTable`);
    /// - one agent has more than `TableBudget.scopesOfOneAgent` scopes (`tooManyScopesForOneAgent`), or more than
    ///   `TableBudget.entriesOfOneAgent` entries over all their lists (`tooManyEntriesForOneAgent`);
    /// - its scopes, rules and grants need more of a section than `TableBudget.mostInPolicy(_:)` (`tooManyInPolicy`),
    ///   cost the string pool more than `TablePoolBudget.policyBytes` (`policyTooCostlyForTable`), or take more of the
    ///   table in all than `TableBudget.policyBytes` (`policyTooLargeForTable`).
    ///
    /// It reads no clock: a grant that has expired counts until the app takes it out of the policy.
    public init(_ policy: Policy) throws(CompileRefusal) {
        try policy.check()
        try policy.paused.checkShares()
        try policy.checkShares()
        self.policy = policy
    }
}
