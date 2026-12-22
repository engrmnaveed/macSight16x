// SPDX-License-Identifier: Apache-2.0

/// A policy that passed the checks made where the app saves one, and the only policy `PolicyCompiler` compiles for
/// anyone outside this package.
///
/// To change the policy, change a `Policy`, admit it, compile it, and only then store it and send the table: a refusal
/// at either step then comes before anything is stored, and the policy in force stays as it was. It is not `Codable`:
/// a policy read from storage or imported is admitted again, since its bytes may have been written by anything.
///
/// It means that the policy's strings are within their two shares of the decision table's string pool
/// (`TablePoolBudget`), so that the pool has room for every pause beside any knowledge base and any registry their
/// readers accept, now and after an update of either. The pauses have a share of their own: a pause is never refused
/// here because the scopes, rules or grants are large.
///
/// It does not mean that every compile succeeds. The table's other caps, its 1,024 actors among them, its 4 MiB, and a
/// domain that is a public suffix, which only the suffix list can say, are still found by the compiler, and a pause
/// can be admitted and its compile then refused for one of them (policy-engine §8.3, §8.7).
public struct AdmittedPolicy: Sendable, Hashable {
    /// The policy. It cannot be set: a policy changed after it was admitted would be compiled without the checks.
    public let policy: Policy

    /// Admits a policy, or refuses it with the first of these that is so:
    /// - two scopes, two rules or two grants have one identifier; one actor has two scopes for one project, or two
    ///   default scopes; or a scope names a project and its owner is not an agent;
    /// - its paused actors cost the pool more than `TablePoolBudget.pausesBytes` (`pausesTooCostlyForTable`);
    /// - its scopes, rules and grants cost more than `TablePoolBudget.policyBytes` (`policyTooCostlyForTable`).
    ///
    /// It reads no clock: a grant that has expired counts until the app takes it out of the policy.
    public init(_ policy: Policy) throws(CompileRefusal) {
        try policy.check()
        let pauses = policy.paused.tablePoolBytes
        guard pauses <= TablePoolBudget.pausesBytes else { throw .pausesTooCostlyForTable(bytes: pauses) }
        let rest = policy.tablePoolBytes
        guard rest <= TablePoolBudget.policyBytes else { throw .policyTooCostlyForTable(bytes: rest) }
        self.policy = policy
    }
}
