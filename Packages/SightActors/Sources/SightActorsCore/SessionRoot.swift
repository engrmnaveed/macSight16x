// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Identifies one agent session: the process that started it, the agent, and the kind of rule that recognized
/// it. Two values are the same session exactly when these three are equal; key sessions on this value. Agent
/// keys are compared byte for byte, never as Swift compares text, which calls canonically equivalent keys equal.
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

    /// Whether two values are the same session: the same process, kind of rule and agent key bytes.
    public static func == (lhs: SessionRoot, rhs: SessionRoot) -> Bool {
        lhs.process == rhs.process && lhs.rule == rhs.rule && lhs.agent.hasSameBytes(as: rhs.agent)
    }

    /// Hashes the process, the kind of rule and the agent key as text. Equal bytes are equal text, so equal roots
    /// hash alike; keys that only read alike share a hash and still compare unequal.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(process)
        hasher.combine(rule)
        hasher.combine(agent)
    }
}
