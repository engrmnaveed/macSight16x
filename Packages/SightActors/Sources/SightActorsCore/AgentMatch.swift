// SPDX-License-Identifier: Apache-2.0

/// What a recognizer found: the agent a process runs, and the kind of rule that recognized it.
public struct AgentMatch: Sendable, Codable, Hashable {
    /// The agent, by its registry key.
    public var agent: AgentKey

    /// The kind of rule that matched.
    public var rule: MatchRule

    /// Makes a match.
    public init(agent: AgentKey, rule: MatchRule) {
        self.agent = agent
        self.rule = rule
    }
}
