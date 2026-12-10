// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet

/// A time-boxed permission to reach one destination (SCP-8, policy-engine §2 step 3).
///
/// It is live from `issued` up to, not including, `expires`, so setting the clock back before its issue ends it too.
/// "Allow once" is not a grant: it is a hold's answer for the flows joined to that hold. "Always" is not a grant
/// either: it is a May reach entry.
///
/// A grant lets flows through, so it matches only a name bound to the address or the address itself, and only
/// outbound flows.
public struct Grant: Sendable, Hashable, Codable {
    /// Whose flows a grant covers, made only through factories that check the agent key of a session.
    public struct Subject: Sendable, Hashable, Codable {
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
        public static func session(root: SessionRoot) throws(ModelRefusal) -> Subject {
            try PolicyText.check(root.agent)
            return Subject(kind: .session(root))
        }

        /// Every flow of one actor.
        public static func actor(_ actor: ActorRef) -> Subject {
            Subject(kind: .actor(actor))
        }

        /// Compares the session root or the actor, agent keys byte for byte.
        public static func == (lhs: Subject, rhs: Subject) -> Bool {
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

    /// The one destination a grant covers.
    public enum Destination: Sendable, Hashable, Codable {
        /// One host name, matched exactly and only when bound to the address.
        case host(DomainName)
        /// One address.
        case address(InternetAddress)
    }

    /// How long a grant lasts.
    public enum Kind: String, Sendable, Codable, Hashable, CaseIterable {
        /// For the rest of one session. The app ends it when the session ends; until then `longest` bounds it.
        case session
        /// Until a time, such as one hour after it was given.
        case untilTime
    }

    /// The longest any grant lasts, in microseconds: 24 hours. A grant is temporary by definition; a permission that
    /// lasts longer is a rule or a scope entry. It also bounds a session grant for an app that never says the session
    /// ended (ruling L5).
    public static let longest: Int64 = 24 * 60 * 60 * PolicyTime.microsecondsPerSecond

    /// Identifies the grant.
    public let id: GrantID

    /// Whose flows it covers.
    public let subject: Subject

    /// The destination it covers.
    public let destination: Destination

    /// How long it lasts.
    public let kind: Kind

    /// When it was given.
    public let issued: PolicyTime

    /// When it ends. It is no longer live at this moment.
    public let expires: PolicyTime

    /// Makes a grant, refusing one that does not expire after it was issued or lasts longer than `longest`, and a
    /// session grant that names no session.
    public init(
        id: GrantID,
        subject: Subject,
        destination: Destination,
        kind: Kind,
        issued: PolicyTime,
        expires: PolicyTime
    ) throws(ModelRefusal) {
        guard issued < expires else { throw .grantEndsBeforeItStarts }
        if kind == .session {
            if case .actor = subject.kind {
                throw .sessionGrantWithoutSession
            }
            // Written test-first: the limit for every grant arrives in the next commit.
            guard expires <= issued.adding(microseconds: Self.longest) else { throw .grantTooLong }
        }
        self.id = id
        self.subject = subject
        self.destination = destination
        self.kind = kind
        self.issued = issued
        self.expires = expires
    }

    /// A grant for the rest of a session, ending `longest` after it was issued at the latest.
    public static func forSession(
        id: GrantID,
        root: SessionRoot,
        destination: Destination,
        issued: PolicyTime
    ) throws(ModelRefusal) -> Grant {
        try Grant(
            id: id,
            subject: Subject.session(root: root),
            destination: destination,
            kind: .session,
            issued: issued,
            expires: issued.adding(microseconds: longest)
        )
    }

    /// Whether the grant is live at a moment: from `issued` up to, not including, `expires`.
    public func isLive(at now: PolicyTime) -> Bool {
        issued <= now && now < expires
    }

    /// Whether the grant covers the destination: an outbound flow whose bound name is exactly the grant's host, or
    /// whose address is the grant's address. A claimed name never matches.
    public func matches(_ flow: FlowDestination) -> Bool {
        guard flow.direction == .known(.outbound) else { return false }
        let pattern: DestinationPattern = switch destination {
        case let .host(name): .host(name)
        case let .address(address): .range(AddressRange(exactly: address))
        }
        return pattern.match(flow, effect: .loosens) == .confirmed
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case subject
        case destination
        case kind
        case issued
        case expires
    }

    /// Decodes a grant, refusing one that does not expire after it was issued or a session grant with no session.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(GrantID.self, forKey: .id),
            subject: container.decode(Subject.self, forKey: .subject),
            destination: container.decode(Destination.self, forKey: .destination),
            kind: container.decode(Kind.self, forKey: .kind),
            issued: container.decode(PolicyTime.self, forKey: .issued),
            expires: container.decode(PolicyTime.self, forKey: .expires)
        )
    }
}
