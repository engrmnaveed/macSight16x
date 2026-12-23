// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a policy, or the knowledge base it is compiled with, could not become a decision table. Each case names the
/// rule that failed and carries nothing of the names or text it was given.
///
/// What is wrong with a policy is found where the app saves it (`AdmittedPolicy`, `PolicyCompiler.admit`), before it is
/// stored: the app shows it, and nothing changes. A compile of an admitted policy refuses only for a fault: the app
/// then puts the current pauses into the last table compiled for a stored policy
/// (`DecisionTable.replacingPauses(with:generation:)`).
public enum CompileRefusal: Error, Sendable, Hashable, PubliclyLoggable {
    // MARK: The policy

    /// A new domain entry that does not stop is on a public suffix (`co.uk`, `github.io`): it would cover every name
    /// registered under it. A Never entry and a Stop rule may name one. Also a domain of a service, which the knowledge
    /// base's reader refuses first.
    case domainIsPublicSuffix
    /// Two scopes have one identifier.
    case repeatedScopeID
    /// Two rules have one identifier.
    case repeatedRuleID
    /// Two grants have one identifier.
    case repeatedGrantID
    /// One actor has two scopes for one project, or two default scopes.
    case twoScopesForOneActorAndProject
    /// A scope names a project but its owner is not an agent: only an agent's sessions have a project.
    case projectScopeWithoutAgent
    /// One agent has `count` scopes, its default one included, more than `limit` (`TableBudget.scopesOfOneAgent`). With
    /// several such agents it is the largest count.
    case tooManyScopesForOneAgent(count: Int, limit: Int)
    /// The lists of one agent's scopes have `count` entries together, more than `limit`
    /// (`TableBudget.entriesOfOneAgent`). With several such agents it is the largest count.
    case tooManyEntriesForOneAgent(count: Int, limit: Int)
    /// The names and keys in the policy's scopes, rules and grants would cost the table's string pool `bytes` bytes,
    /// more than `TablePoolBudget.policyBytes`.
    case policyTooCostlyForTable(bytes: Int)
    /// The paused actors' keys and signatures would cost the table's string pool `bytes` bytes, more than
    /// `TablePoolBudget.pausesBytes`. Pausing every agent at once costs nothing.
    case pausesTooCostlyForTable(bytes: Int)
    /// The policy's scopes, rules and grants may need `count` records of a section of the table, more than `limit`, the
    /// policy's share of it (`TableBudget.mostInPolicy(_:)`).
    case tooManyInPolicy(TableSection, count: Int, limit: Int)
    /// The policy's scopes, rules and grants may take `bytes` bytes of the table, records and strings, more than
    /// `TableBudget.policyBytes`.
    case policyTooLargeForTable(bytes: Int)
    /// `count` actors would be paused one by one, more than `limit` (`TableBudget.pausedActors`). Pausing every agent
    /// at once is not counted and is never refused, so a view that shows this offers it.
    case tooManyPausedActors(count: Int, limit: Int)

    // MARK: The knowledge base

    /// Two services have one key.
    case serviceListedTwice
    /// A domain or a block is listed twice, in one service or in two.
    case destinationListedTwice
    /// A service lists no domain, shared domain or block.
    case serviceWithoutDestinations
    /// A service lists more port ranges than `TableLimits.portRangesPerService`.
    case tooManyPortRanges
    /// A shared domain is a public suffix under the ICANN section of the list (`co.uk`). Only a suffix of the private
    /// section (`github.io`) or a registrable name may be shared.
    case sharedDomainIsPublicSuffix
    /// A service's key in a knowledge base is not a key the policy's rule allows. A service is never left out for it: a
    /// Never on that service would then match nothing.
    case knowledgeBaseKeyNotAllowed
    /// A domain or shared domain in a knowledge base is not a name the policy's rule allows. It is never left out.
    case knowledgeBaseDomainNotAllowed
    /// The digest given with a knowledge base has fewer than 8 bytes, so the header cannot say which file it came from.
    case knowledgeBaseDigestTooShort

    // MARK: The table made

    /// A rule's entries in the table made are not what its destination names. A backstop: the compiler makes them
    /// from the destination, so this never happens.
    case ruleNotOfItsTarget
    /// The table made has an entry that lets flows through on a domain while the suffix list is not known. A
    /// backstop: the compiler holds such an entry as an exact host, so this never happens.
    case passingDomainWithSuffixListNotKnown

    // MARK: Size

    /// A section would hold more records than its cap, without any session or history: what the app observed is
    /// left out to fit, never refused. A backstop: an admitted policy is within its shares, so none is refused for it.
    case tooManyRecords(TableSection)
    /// The table would be larger than `TableLimits.totalBytes`, without any session or history. A backstop, like
    /// `tooManyRecords`.
    case tooLarge
}
