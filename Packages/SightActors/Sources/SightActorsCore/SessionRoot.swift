// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Identifies one agent session: the process that started it, the agent, and the kind of rule that recognized
/// it. Two values are the same session exactly when these three are equal; key sessions on this value.
///
/// The sessions it was started inside are carried beside it, as a `SessionChain`, never inside it, so one
/// session is always one value.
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
