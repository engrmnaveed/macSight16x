// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Whose flows a grant covers, made only through factories that check the agent key of a session.
public struct GrantSubject: Sendable, Hashable, Codable {
    /// Which kind of subject, and what names it.
    public enum Kind: Sendable {
        /// One session of an agent.
        case session(SessionRoot)
        /// Every flow of one actor.
        case actor(ActorRef)
    }

    /// Which kind of subject, and what names it.
    public let kind: Kind

    private init(kind: Kind) {
        self.kind = kind
    }

    /// One session of an agent, refusing a session whose agent key is not of the registry's form.
    public static func session(root: SessionRoot) throws(ModelRefusal) -> GrantSubject {
        try PolicyText.check(root.agent)
        return GrantSubject(kind: .session(root))
    }

    /// Every flow of one actor.
    public static func actor(_ actor: ActorRef) -> GrantSubject {
        GrantSubject(kind: .actor(actor))
    }

    /// Compares the session root or the actor, agent keys byte for byte.
    public static func == (lhs: GrantSubject, rhs: GrantSubject) -> Bool {
        switch (lhs.kind, rhs.kind) {
        case let (.session(left), .session(right)): PolicyText.same(left, right)
        case let (.actor(left), .actor(right)): left == right
        default: false
        }
    }

    /// Hashes the kind and its bytes.
    public func hash(into hasher: inout Hasher) {
        switch kind {
        case let .session(root):
            hasher.combine(0)
            PolicyText.hash(root, into: &hasher)
        case let .actor(actor):
            hasher.combine(1)
            hasher.combine(actor)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case session
        case actor
    }

    /// Decodes `{"session": root}` or `{"actor": actor}`, and checks the agent key again.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.allKeys.count == 1, let key = container.allKeys.first else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "A grant's subject is coded under exactly one key."
            ))
        }
        switch key {
        case .session: self = try Self.session(root: container.decode(SessionRoot.self, forKey: .session))
        case .actor: self = try Self.actor(container.decode(ActorRef.self, forKey: .actor))
        }
    }

    /// Encodes the subject under one key.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch kind {
        case let .session(root): try container.encode(root, forKey: .session)
        case let .actor(actor): try container.encode(actor, forKey: .actor)
        }
    }
}
