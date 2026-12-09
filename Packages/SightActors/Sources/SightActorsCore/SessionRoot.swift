// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The process that started an agent's session, the agent, and the kind of rule that recognized it.
public struct SessionRoot: Sendable, Codable, Hashable {
    /// The process that runs the agent and started the session.
    public var process: ProcessKey

    /// The agent, by its registry key.
    public var agent: AgentKey

    /// The kind of rule that recognized the agent.
    public var rule: MatchRule

    /// Makes a session root.
    public init(process: ProcessKey, agent: AgentKey, rule: MatchRule) {
        self.process = process
        self.agent = agent
        self.rule = rule
    }
}
