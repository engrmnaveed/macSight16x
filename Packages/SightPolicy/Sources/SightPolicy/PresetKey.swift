// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Names a scope preset: one row of policy-engine §3.
public enum PresetKey: String, Sendable, Codable, Hashable, CaseIterable {
    /// The agent's model provider, code hosting, package registries, documentation and this Mac.
    case codingAgent = "coding-agent"
    /// The agent's model provider and this Mac.
    case modelOnly = "model-only"
    /// Everything, with first contacts noted.
    case trusted
    /// An assistant bot's model provider, the services it is connected to, and inbound flows from this Mac.
    case assistantBot = "assistant-bot"
    /// Whatever the person sets.
    case custom

    /// The preset a registry entry starts with.
    public init(_ preset: RegistryEntry.ScopePreset) {
        switch preset {
        case .codingAgent: self = .codingAgent
        case .modelOnly: self = .modelOnly
        case .assistantBot: self = .assistantBot
        }
    }
}
