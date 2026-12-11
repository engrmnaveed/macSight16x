// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// A recognizer the session engine can use: which agent a process runs, which registry file says so, and what that
/// file says about each agent that starts sessions.
///
/// It claims only what a record carries, as the registry's matcher does: a signature rule only for a signature
/// anchored to Apple, with a team, that is not ad hoc, and a path rule only for a known path. The resolver checks that
/// itself before a process can start a session; the engine also asks the recognizer which members of a session run
/// its agent, to know whether they hold it open, and does not check that answer again.
///
/// Two recognizers with the same `identity` must give the same answers: the engine tells its memory of a change, and
/// resolves running processes again, only when the identity changes.
public protocol SessionAgentRecognizer: SessionRootRecognizer {
    /// Which registry file it reads.
    var identity: RegistryIdentity { get }

    /// What the registry says about an agent that starts sessions, or `nil` if it says nothing.
    func facts(of agent: AgentKey) -> SessionAgentFacts?
}

/// What the registry says about the agent a session is of, as it said when the session was recognized.
public struct SessionAgentFacts: Sendable, Hashable {
    /// Whether its sessions are an agent's or a bot's.
    public let kind: SessionKind

    /// Where it is used.
    public let surface: RegistryEntry.Surface

    /// The scope preset it starts with.
    public let defaultScope: RegistryEntry.ScopePreset

    /// Makes the facts of an agent.
    public init(kind: SessionKind, surface: RegistryEntry.Surface, defaultScope: RegistryEntry.ScopePreset) {
        self.kind = kind
        self.surface = surface
        self.defaultScope = defaultScope
    }
}

extension AgentMatcher: SessionAgentRecognizer {
    /// The facts of the entry that starts sessions of this agent, its key compared byte for byte.
    public func facts(of agent: AgentKey) -> SessionAgentFacts? {
        let key = agent.rawValue.utf8
        guard let entry = registry.entries
            .first(where: { $0.isSessionRoot && $0.key.rawValue.utf8.elementsEqual(key) }),
            let kind = SessionKind(registry: entry.kind)
        else { return nil }
        return SessionAgentFacts(kind: kind, surface: entry.surface, defaultScope: entry.defaultScope)
    }
}
