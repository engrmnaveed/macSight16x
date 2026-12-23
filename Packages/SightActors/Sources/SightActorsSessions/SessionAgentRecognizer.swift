// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// A recognizer the session engine can use: which agent a process runs, which registry file says so, and what is known
/// of each agent that starts sessions.
///
/// It claims only what a record carries, as the registry's matcher does: a signature rule only for a signature
/// anchored to Apple, with a team, that is not ad hoc, and a path rule only for a known path. The resolver checks that
/// itself before a process can start a session; the engine also asks the recognizer which members of a session run
/// its agent, to know whether they hold it open, and does not check that answer again.
///
/// Two recognizers with the same `fullIdentity` must recognize the same agents, by the same keys: the engine tells its
/// memory of a change, and resolves running processes again, only when that changes. What is known of an agent
/// (`facts(of:)`) may differ between them: the engine asks for it when a session starts, and takes every recognizer it
/// is given into use.
public protocol SessionAgentRecognizer: SessionRootRecognizer {
    /// Which registry file it reads. Two that read one file may still differ by what the person said.
    var identity: RegistryIdentity { get }

    /// Everything that decides which agents it recognizes. There is no default: one that reads more than a registry
    /// file and forgot to say so would change with nobody told. It is for the engine and the seam to compare, and does
    /// not tell whether two recognizers are the same: `facts(of:)` may differ. So whoever has a new one hands it over
    /// (`SessionService.replaceRecognizer(_:)`), whatever this says.
    var fullIdentity: RecognizerIdentity { get }

    /// What is known of an agent that starts sessions, or `nil` if nothing is.
    func facts(of agent: AgentKey) -> SessionAgentFacts?
}

/// What was known of the agent a session is of when the session was recognized: from the registry, or from the person.
public struct SessionAgentFacts: Sendable, Hashable {
    /// Whether its sessions are an agent's or a bot's.
    public let kind: SessionKind

    /// Where it is used, or `nil` if nothing says: the person told Sight about it, and the registry does not list it.
    public let surface: RegistryEntry.Surface?

    /// The scope preset it starts with, or `nil` for one with none: again, an agent the registry does not list.
    public let defaultScope: RegistryEntry.ScopePreset?

    /// Makes the facts of an agent.
    public init(kind: SessionKind, surface: RegistryEntry.Surface?, defaultScope: RegistryEntry.ScopePreset?) {
        self.kind = kind
        self.surface = surface
        self.defaultScope = defaultScope
    }
}

extension AgentMatcher: SessionAgentRecognizer {
    /// The registry file alone: the matcher reads nothing else.
    public var fullIdentity: RecognizerIdentity {
        RecognizerIdentity(registry: identity)
    }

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
