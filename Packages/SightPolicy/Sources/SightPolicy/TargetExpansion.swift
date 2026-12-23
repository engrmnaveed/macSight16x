// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// What the entries that name a group of destinations stand for: a category, a service, an agent's own model
/// provider and the services it is connected to.
///
/// The compiler is given one built from the destination knowledge base and the registry. Until the knowledge base
/// exists (M2-09) it is a stand-in, and nothing yet says which services an agent is connected to, so those expand to
/// nothing. A key it does not know expands to nothing too: such an entry matches no destination.
///
/// It is a flat list, so it cannot say what lies beneath another service's domain or block, which an entry on a
/// category or a service covers only to tighten (policy-engine §8.2). The evaluator decides that from the compiled
/// table.
public protocol TargetExpansion {
    /// The domains and blocks of every service the knowledge base places in a category.
    func patterns(forCategory category: CategoryKey) -> [DestinationPattern]

    /// The domains and blocks of one service.
    func patterns(forService service: ServiceKey) -> [DestinationPattern]

    /// The hosts of an agent's own model provider, from the registry's `modelHosts`.
    func modelProviderPatterns(forAgent agent: AgentKey) -> [DestinationPattern]

    /// The destinations of the services an agent is connected to.
    func connectedServicePatterns(forAgent agent: AgentKey) -> [DestinationPattern]
}
