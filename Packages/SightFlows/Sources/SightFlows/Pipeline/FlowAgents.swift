// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// What the registry says of one agent, as far as a stored connection needs it.
public struct FlowAgent: Sendable, Hashable {
    /// Whether its sessions are an agent's or a bot's.
    public let kind: SessionKind

    /// Its name, which the store keeps so that its connections still read by a name if a later registry drops it.
    public let name: ObservedString?

    /// Makes an agent's facts.
    public init(kind: SessionKind, name: ObservedString?) {
        self.kind = kind
        self.name = name
    }
}

/// The agents the registry in use names, by their keys, compared byte for byte. The app hands the list in, and again
/// when the registry changes.
public struct FlowAgents: Sendable, Hashable {
    /// No agent at all. A session's connections are then an agent's, with no name.
    public static let none = FlowAgents([])

    private let agents: [[UInt8]: FlowAgent]

    /// Makes a list. Of two entries with one key the first stands.
    public init(_ agents: some Sequence<(key: AgentKey, agent: FlowAgent)>) {
        self.agents = Dictionary(
            agents.map { (Array($0.key.rawValue.utf8), $0.agent) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// What is known of an agent, or `nil` when the registry does not name it.
    func agent(_ key: AgentKey) -> FlowAgent? {
        agents[Array(key.rawValue.utf8)]
    }
}
