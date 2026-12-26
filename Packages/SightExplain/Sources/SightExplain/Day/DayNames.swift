// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightFlows
import SightNet

/// What gives the actors and the places of a stored day their names: the agents and bots Sight knows, the browsers it
/// knows, and the services.
///
/// The store keeps who and where as evidence, an actor's key and an address, and never a name that a data file gives.
/// So names are given as a day is read, by what is known then, and a day that was told by other names is told again
/// from its start (`StoredDays.change(to:)`).
public struct DayNames: Sendable {
    /// The programs that may be called a browser. They must be those the pipeline goes by.
    let browsers: BrowserList

    /// The services a host name tied to an address leads to, or `nil` where no source of the day has names.
    let services: DestinationKnowledgeBase?

    private let agents: [AgentKey: RegistryEntry]

    /// Makes the names from the agents and bots of the registry in use, the browsers the pipeline goes by, and the
    /// services, which only a source that has names needs.
    public init(
        agents: some Sequence<RegistryEntry>,
        browsers: BrowserList,
        services: DestinationKnowledgeBase? = nil
    ) {
        self.agents = Dictionary(agents.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        self.browsers = browsers
        self.services = services
    }

    /// Whether a bot is among the agents and bots of the registry.
    var recognizesBots: Bool {
        agents.values.contains { $0.kind == .bot }
    }

    /// Whether nobody is, as where no registry file could be used (`AgentMatcher.empty`).
    var recognizesNone: Bool {
        agents.isEmpty
    }

    /// The registry's entry for a stored agent or bot, or `nil` for any other actor, and for one the registry in use
    /// does not list. Keys are the same only byte for byte, as the store has them.
    func entry(of actor: ActorKey) -> RegistryEntry? {
        guard actor.kind == .registryAgent, let text = String(validating: actor.payload, as: UTF8.self),
              let entry = agents[AgentKey(rawValue: text)], entry.key.rawValue.utf8.elementsEqual(actor.payload)
        else { return nil }
        return entry
    }

    /// Whether a day told by the other names is told by these as well. Services cannot be compared, so with any the
    /// answer is no.
    func givesTheSame(as other: DayNames) -> Bool {
        services == nil && other.services == nil && agents == other.agents && browsers == other.browsers
    }
}

extension DayNames: PlaceholderPrinting {
    /// A fixed placeholder. The names and the paths are never printed.
    public static let placeholder = "<day names>"
}
