// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Who a scope, a grant or a pause belongs to. Never a path or a name: an agent by its registry key, an app by its
/// signature. Compared byte for byte.
///
/// "Everyone" is not an actor: only a rule can name it (`RuleSubject.everyone`).
public struct ActorRef: Sendable, Hashable, Codable {
    /// Which kind of actor, and what names it.
    public enum Kind: Sendable, Hashable {
        /// An agent or bot, by its registry key.
        case agent(AgentKey)
        /// An app, by its signature.
        case app(AppSignature)
        /// macOS itself.
        case system
    }

    /// Which kind of actor, and what names it.
    public let kind: Kind

    private init(kind: Kind) {
        self.kind = kind
    }

    /// An agent or bot, refusing a key that is not 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`, the registry's
    /// rule for its keys.
    public static func agent(key: AgentKey) throws(ModelRefusal) -> ActorRef {
        guard PolicyText.isKey(key.rawValue) else { throw .keyNotAllowed }
        return ActorRef(kind: .agent(key))
    }

    /// An app, by its signature.
    public static func app(signature: AppSignature) -> ActorRef {
        ActorRef(kind: .app(signature))
    }

    /// macOS itself.
    public static let system = ActorRef(kind: .system)

    /// The agent's key, if the actor is an agent or bot.
    public var agent: AgentKey? {
        if case let .agent(key) = kind {
            key
        } else {
            nil
        }
    }

    /// Compares agent keys and signatures byte for byte.
    public static func == (lhs: ActorRef, rhs: ActorRef) -> Bool {
        switch (lhs.kind, rhs.kind) {
        case let (.agent(left), .agent(right)): PolicyText.same(left.rawValue, right.rawValue)
        case let (.app(left), .app(right)): left == right
        case (.system, .system): true
        default: false
        }
    }

    /// Hashes the kind and its bytes.
    public func hash(into hasher: inout Hasher) {
        switch kind {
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

    private enum CodingKeys: String, CodingKey {
        case agent
        case app
        case system
    }

    /// Decodes `{"agent": key}`, `{"app": signature}` or `{"system": true}`, and checks the key or signature again.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.allKeys.count == 1, let key = container.allKeys.first else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "An actor is coded under exactly one of the keys \"agent\", \"app\" and \"system\"."
            ))
        }
        switch key {
        case .agent: self = try Self.agent(key: AgentKey(rawValue: container.decode(String.self, forKey: .agent)))
        case .app: self = try Self.app(signature: container.decode(AppSignature.self, forKey: .app))
        case .system:
            guard try container.decode(Bool.self, forKey: .system) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .system,
                    in: container,
                    debugDescription: "macOS is coded as {\"system\": true}."
                )
            }
            self = .system
        }
    }

    /// Encodes `{"agent": key}`, `{"app": signature}` or `{"system": true}`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch kind {
        case let .agent(key): try container.encode(key.rawValue, forKey: .agent)
        case let .app(signature): try container.encode(signature, forKey: .app)
        case .system: try container.encode(true, forKey: .system)
        }
    }
}
