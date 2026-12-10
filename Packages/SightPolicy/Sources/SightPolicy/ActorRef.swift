// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Who a scope, a grant or a pause belongs to. Never a path or a name: an agent by its registry key, an app by its
/// signature. Compared byte for byte.
///
/// "Everyone" is not an actor: only a rule can name it (`RuleSubject.everyone`).
public enum ActorRef: Sendable, Hashable, Codable {
    /// An agent or bot, by its registry key.
    case agent(key: AgentKey)
    /// An app, by its signature.
    case app(signature: AppSignature)
    /// macOS itself.
    case system

    /// The agent's key, if the actor is an agent or bot.
    public var agent: AgentKey? {
        if case let .agent(key) = self {
            key
        } else {
            nil
        }
    }

    /// Compares agent keys and signatures byte for byte.
    public static func == (lhs: ActorRef, rhs: ActorRef) -> Bool {
        switch (lhs, rhs) {
        case let (.agent(left), .agent(right)): PolicyText.same(left.rawValue, right.rawValue)
        case let (.app(left), .app(right)): left == right
        case (.system, .system): true
        default: false
        }
    }

    /// Hashes the case and its bytes.
    public func hash(into hasher: inout Hasher) {
        switch self {
        case let .agent(key):
            hasher.combine(0)
            PolicyText.hash(key.rawValue, into: &hasher)
        case let .app(signature):
            hasher.combine(1)
            hasher.combine(signature)
        case .system:
            hasher.combine(2)
        }
    }
}
