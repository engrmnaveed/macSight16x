// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why a policy, or the knowledge base it is compiled with, could not become a decision table. Each case names the
/// rule that failed and carries nothing of the names or text it was given. The app shows it and keeps the last table
/// it sent.
public enum CompileRefusal: Error, Sendable, Hashable, PubliclyLoggable {
    // MARK: The policy

    /// A domain entry, or a domain of a service, is a public suffix (`co.uk`, `github.io`): it would cover every name
    /// registered under it.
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
    /// A session lists more enclosing sessions than `TableLimits.sessionsInChain`, or a negative number left out.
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

    // MARK: Size

    /// A section would hold more records than its cap.
    case tooManyRecords(TableSection)
    /// The table would be larger than `TableLimits.totalBytes`.
    case tooLarge
}
