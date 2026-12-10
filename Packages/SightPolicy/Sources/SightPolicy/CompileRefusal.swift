// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a policy, or the knowledge base it is compiled with, could not become a decision table. Each case names the
/// rule that failed and carries nothing of the names or text it was given. The app shows it and keeps the last table
/// it sent.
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
    /// One session is listed twice.
    case sessionListedTwice
    /// A session lists more enclosing sessions than `TableLimits.sessionsInChain`, a negative number left out, itself,
    /// or one enclosing session twice.
    case sessionChainNotValid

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

    // MARK: The table made

    /// A rule's entries in the table made are not what its destination names. A backstop: the compiler makes them
    /// from the destination, so this never happens.
    case ruleNotOfItsTarget
    /// The table made has an entry that lets flows through on a domain while the suffix list is not known. A
    /// backstop: the compiler holds such an entry as an exact host, so this never happens.
    case passingDomainWithSuffixListNotKnown

    // MARK: Size

    /// A section would hold more records than its cap, without any history: history is left out to fit, never
    /// refused.
    case tooManyRecords(TableSection)
    /// The table would be larger than `TableLimits.totalBytes`, without any history.
    case tooLarge
}
