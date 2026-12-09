// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A session that another was started inside: its root process, its agent, and the kind of rule that
/// recognized it.
public struct EnclosingSession: Sendable, Codable, Hashable {
    /// The process that started the enclosing session.
    public var process: ProcessKey

    /// The enclosing session's agent.
    public var agent: AgentKey

    /// The kind of rule that recognized that agent.
    public var rule: MatchRule

    /// Makes an enclosing session.
    public init(process: ProcessKey, agent: AgentKey, rule: MatchRule) {
        self.process = process
        self.agent = agent
        self.rule = rule
    }
}
