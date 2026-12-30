// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One agent, bot or app the registry knows, as its file states it once every rule of the schema holds.
///
/// There is no way to make one except reading a registry file (`AgentRegistry`), so every entry has passed those
/// rules. For the same reason it is not `Codable`: an entry that arrived any other way would not have.
public struct RegistryEntry: Sendable, Hashable {
    /// What kind of actor an entry is. `system` is not among them: only the resolver decides that.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// Software that acts for a person, in sessions.
        case agent
        /// An agent that runs on its own, unattended.
        case bot
        /// An app a person uses, such as a local model runtime or an editor with an agent mode. It has no sessions.
        case app
    }

    /// Where the software is used.
    public enum Surface: String, Sendable, Hashable, CaseIterable {
        /// In a terminal.
        case cli
        /// As a desktop app.
        case desktop
        /// Inside an editor.
        case ide
        /// Inside a browser. An entry with this surface starts no sessions (`RegistryRefusal.browserStartsSessions`),
        /// and each signature it has is a listed browser's (`../decisions.md` #98).
        case browser
        /// As a background service.
        case service
    }

    /// The scope preset an entry starts with (policy-engine §3). Only presets that narrow what an agent may reach
    /// can come from a data file: `Trusted` widens it to everything, and `Custom` is the person's own.
    public enum ScopePreset: String, Sendable, Hashable, CaseIterable {
        /// The agent's model provider, code hosting, package registries, documentation and this Mac.
        case codingAgent = "coding-agent"
        /// The agent's model provider and this Mac only.
        case modelOnly = "model-only"
        /// An assistant bot's model provider and the services it is connected to.
        case assistantBot = "assistant-bot"
    }

    /// Names the entry. It comes from the registry, never from a process.
    public let key: AgentKey

    /// The name shown for it. From the registry file: untrusted until the file is verified.
    public let name: ObservedString

    /// Who makes it. From the registry file: untrusted until the file is verified.
    public let vendor: ObservedString

    /// What kind of actor it is.
    public let kind: Kind

    /// Where it is used.
    public let surface: Surface

    /// Whether a process it recognizes starts a session. Always `false` for an app and for the surface `browser`.
    public let isSessionRoot: Bool

    /// The rules that recognize its programs, 1 to `RegistryLimits.rules` of them.
    public let rules: [RegistryRule]

    /// The hosts of its model provider: lower-case host names. M2-09 decides how they meet the destination
    /// knowledge base.
    public let modelHosts: [ObservedString]

    /// The scope preset it starts with.
    public let defaultScope: ScopePreset
}

public extension RegistryEntry {
    /// Whether it is an app with an agent of its own that nothing tells apart from the app: an editor. An app that is
    /// none, such as a chat app or a model runtime, has no mark for what it is (actors-and-agents §3).
    var hasOwnAgent: Bool {
        kind == .app && surface == .ide
    }
}
