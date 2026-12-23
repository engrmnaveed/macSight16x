// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
import SightPolicy

/// What the group entries of the sample scopes stand for, read from the demo's knowledge base through the one door a
/// category or a service expands by (`DestinationKnowledgeBase.scopeDomains`), so that the sample scopes are read by
/// the policy's own matching.
struct DemoExpansion: TargetExpansion {
    let knowledgeBase: DestinationKnowledgeBase

    func patterns(forCategory category: CategoryKey) -> [DestinationPattern] {
        DestinationCategory(rawValue: category.rawValue).map { Self.patterns(knowledgeBase.scopeDomains(in: $0)) } ?? []
    }

    func patterns(forService service: ServiceKey) -> [DestinationPattern] {
        let listed = knowledgeBase.services.first { $0.key.rawValue == service.rawValue }
        return listed.map { Self.patterns(knowledgeBase.scopeDomains(of: $0.key)) } ?? []
    }

    /// None: the registry gives no agent's model hosts yet.
    func modelProviderPatterns(forAgent _: AgentKey) -> [DestinationPattern] {
        []
    }

    /// None: nothing says yet which services an agent is connected to.
    func connectedServicePatterns(forAgent _: AgentKey) -> [DestinationPattern] {
        []
    }

    private static func patterns(_ domains: [HostName]) -> [DestinationPattern] {
        domains.compactMap { try? .domain(DomainName($0.untrusted)) }
    }
}
