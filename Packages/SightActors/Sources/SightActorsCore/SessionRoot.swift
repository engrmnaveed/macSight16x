// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The process that started an agent's session, the agent, the kind of rule that recognized it, and the
/// sessions it was started inside.
public struct SessionRoot: Sendable, Codable, Hashable {
    /// The most enclosing sessions a root carries. Past it, the outermost is kept with the nearest ones.
    public static let enclosingLimit = 4

    /// The process that runs the agent and started the session.
    public var process: ProcessKey

    /// The agent, by its registry key.
    public var agent: AgentKey

    /// The kind of rule that recognized the agent.
    public var rule: MatchRule

    /// The sessions this one was started inside, the outermost first and the one it was started in last.
    ///
    /// Empty when it was started inside no session. A session started inside another always carries it, so
    /// nothing that reads this session loses the outer agent. When the sessions are nested deeper than
    /// `enclosingLimit`, the outermost is kept with the nearest ones, and `enclosingLeftOut` counts the rest.
    public var enclosing: [EnclosingSession]

    /// How many enclosing sessions between the outermost and the nearest ones were left out.
    public var enclosingLeftOut: Int

    /// Makes a session root.
    public init(
        process: ProcessKey,
        agent: AgentKey,
        rule: MatchRule,
        enclosing: [EnclosingSession] = [],
        enclosingLeftOut: Int = 0
    ) {
        self.process = process
        self.agent = agent
        self.rule = rule
        self.enclosing = enclosing
        self.enclosingLeftOut = enclosingLeftOut
    }

    /// Whether it was started inside another session.
    public var isNested: Bool {
        !enclosing.isEmpty
    }
}

extension SessionRoot {
    /// A new session root for a process started inside `outer`, carrying `outer` and every session it was
    /// started inside, within `enclosingLimit`.
    static func started(
        by process: ProcessKey,
        agent: AgentKey,
        rule: MatchRule,
        inside outer: SessionRoot?
    ) -> SessionRoot {
        guard let outer else { return SessionRoot(process: process, agent: agent, rule: rule) }
        var enclosing = outer.enclosing
        enclosing.append(EnclosingSession(process: outer.process, agent: outer.agent, rule: outer.rule))
        var leftOut = outer.enclosingLeftOut
        let excess = enclosing.count - enclosingLimit
        if excess > 0 {
            // Keep the outermost, which the person started, and the nearest ones.
            enclosing.removeSubrange(1 ..< 1 + excess)
            leftOut += excess
        }
        return SessionRoot(process: process, agent: agent, rule: rule, enclosing: enclosing, enclosingLeftOut: leftOut)
    }
}
