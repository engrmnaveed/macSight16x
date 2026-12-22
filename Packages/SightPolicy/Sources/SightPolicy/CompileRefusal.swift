// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a policy, or the knowledge base it is compiled with, could not become a decision table. Each case names the
/// rule that failed and carries nothing of the names or text it was given. The app shows it and keeps the last table
/// it sent. Those that need only the policy are found where the app saves it (`AdmittedPolicy`), before it is stored.
public enum CompileRefusal: Error, Sendable, Hashable, PubliclyLoggable {
    // MARK: The policy

    /// A domain entry that does not stop, or a domain of a service, is a public suffix (`co.uk`, `github.io`): it
    /// would cover every name registered under it. A Never entry and a Stop rule may name one.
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
    /// The names and keys in the policy's scopes, rules and grants would cost the table's string pool `bytes` bytes,
    /// more than `TablePoolBudget.policyBytes`.
    case policyTooCostlyForTable(bytes: Int)
    /// The paused actors' keys and signatures would cost the table's string pool `bytes` bytes, more than
    /// `TablePoolBudget.pausesBytes`. Pausing every agent at once costs nothing.
    case pausesTooCostlyForTable(bytes: Int)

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
    /// left out to fit, never refused.
    case tooManyRecords(TableSection)
    /// The table would be larger than `TableLimits.totalBytes`, without any session or history.
    case tooLarge
}
