// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Whether a session is an agent's or a bot's.
///
/// It follows what the person said of the program, and else the registry; nothing observed decides it. How long a
/// session has been alive and how it was started are evidence of being unattended (`UnattendedEvidence`), shown to the
/// person, and never change this kind: a kind decides which scope a session gets, and staying alive must not change a
/// scope.
public enum SessionKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// An agent: software that acts for a person, in sessions.
    case agent

    /// A bot: an agent that runs on its own, unattended.
    case bot

    /// The kind of session an entry of the registry starts, or `nil` for an app, which has none.
    public init?(registry kind: RegistryEntry.Kind) {
        switch kind {
        case .agent: self = .agent
        case .bot: self = .bot
        case .app: return nil
        }
    }
}
