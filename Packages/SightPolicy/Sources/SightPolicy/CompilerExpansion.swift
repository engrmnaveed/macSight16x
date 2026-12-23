// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What the entries that name a group of destinations stand for, read from what the policy is compiled with: the
/// knowledge base for a category or a service, the registry for an agent's own model provider. These are the domains,
/// hosts and blocks the compiled table holds for them, so a policy can be read without one. Whose a destination is that
/// several of them cover, `DestinationClasses.owners(of:namesOnly:)` says.
struct CompilerExpansion: TargetExpansion {
    private var categories: [CategoryKey: [DestinationPattern]] = [:]
    private var services: [ServiceKey: [DestinationPattern]] = [:]
    private var modelHosts: [ActorRef: [DestinationPattern]] = [:]

    /// Reads the compiler's data.
    ///
    /// - Parameter namesOnly: Whether a service's domain stands for its own name only, and not for the names under it.
    init(_ compiler: PolicyCompiler, namesOnly: Bool = false) {
        let domain = namesOnly ? DestinationPattern.host : DestinationPattern.domain
        for service in compiler.classes.services {
            // Never a domain that many customers share, which an entry does not cover.
            let patterns = service.domains.map(domain) + service.blocks.map(DestinationPattern.range)
            services[service.key] = patterns
            categories[service.category, default: []] += patterns
        }
        for entry in compiler.registry.entries where !entry.modelHosts.isEmpty {
            guard let agent = try? ActorRef.agent(key: entry.key) else { continue }
            modelHosts[agent] = entry.modelHosts.compactMap { try? DomainName($0.untrusted) }
                .map(DestinationPattern.host)
        }
    }

    func patterns(forCategory category: CategoryKey) -> [DestinationPattern] {
        categories[category] ?? []
    }

    func patterns(forService service: ServiceKey) -> [DestinationPattern] {
        services[service] ?? []
    }

    func modelProviderPatterns(forAgent agent: AgentKey) -> [DestinationPattern] {
        (try? ActorRef.agent(key: agent)).flatMap { modelHosts[$0] } ?? []
    }

    /// Nothing says yet which services an agent is connected to.
    func connectedServicePatterns(forAgent _: AgentKey) -> [DestinationPattern] {
        []
    }
}
