// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whose flows a rule covers, from the narrowest to the widest (policy-engine §2).
///
/// It is made only through factories that check every agent key it names against the registry's rule for keys, so a
/// rule cannot name a key the registry would refuse: such a rule would never apply, and a Stop rule would fail open.
public struct RuleSubject: Sendable, Hashable, Codable {
    /// Which kind of subject, and what names it.
    public enum Kind: Sendable {
        /// One session of an agent.
        case session(SessionRoot)
        /// An agent's sessions in one project. Only an agent's sessions have a project.
        case agentInProject(AgentKey, ProjectID)
        /// Every flow of one actor.
        case actor(ActorRef)
        /// Every flow.
        case everyone
    }

    /// Which kind of subject, and what names it.
    public let kind: Kind

    private init(kind: Kind) {
        self.kind = kind
    }

    /// One session of an agent, refusing a session whose agent key is not of the registry's form.
    public static func session(root: SessionRoot) throws(ModelRefusal) -> RuleSubject {
        try PolicyText.check(root.agent)
        return RuleSubject(kind: .session(root))
    }

    /// An agent's sessions in one project, refusing an agent key that is not of the registry's form.
    public static func agentInProject(agent: AgentKey, project: ProjectID) throws(ModelRefusal) -> RuleSubject {
        try PolicyText.check(agent)
        return RuleSubject(kind: .agentInProject(agent, project))
    }

    /// Every flow of one actor.
    public static func actor(_ actor: ActorRef) -> RuleSubject {
        RuleSubject(kind: .actor(actor))
    }

    /// Every flow.
    public static let everyone = RuleSubject(kind: .everyone)

    /// How narrow the subject is, for ordering rules: 0 for a session, 1 for an agent in a project, 2 for an actor,
    /// 3 for everyone.
    public var specificity: Int {
        switch kind {
        case .session: 0
        case .agentInProject: 1
        case .actor: 2
        case .everyone: 3
        }
    }

    /// The agent the subject names, whose model provider and connected services a rule's destination means.
    public var agent: AgentKey? {
        switch kind {
        case let .session(root): root.agent
        case let .agentInProject(agent, _): agent
        case let .actor(actor): actor.agent
        case .everyone: nil
        }
    }

    /// Compares agent keys byte for byte.
    public static func == (lhs: RuleSubject, rhs: RuleSubject) -> Bool {
        switch (lhs.kind, rhs.kind) {
        case let (.session(left), .session(right)):
            PolicyText.same(left, right)
        case let (.agentInProject(leftAgent, leftProject), .agentInProject(rightAgent, rightProject)):
            leftProject == rightProject && PolicyText.same(leftAgent.rawValue, rightAgent.rawValue)
        case let (.actor(left), .actor(right)):
            left == right
        case (.everyone, .everyone):
            true
        default:
            false
        }
    }

    /// Hashes the kind and its bytes.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(specificity)
        switch kind {
        case let .session(root):
            PolicyText.hash(root, into: &hasher)
        case let .agentInProject(agent, project):
            PolicyText.hash(agent.rawValue, into: &hasher)
            hasher.combine(project)
        case let .actor(actor):
            hasher.combine(actor)
        case .everyone:
            break
        }
    }

    private enum CodingKeys: String, CodingKey {
        case session
        case agentInProject
        case actor
        case everyone
    }

    private enum ProjectKeys: String, CodingKey {
        case agent
        case project
    }

    /// Decodes `{"session": root}`, `{"agentInProject": {"agent": key, "project": id}}`, `{"actor": actor}` or
    /// `{"everyone": true}`, and checks every agent key again.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.allKeys.count == 1, let key = container.allKeys.first else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "A rule's subject is coded under exactly one key."
            ))
        }
        switch key {
        case .session:
            self = try Self.session(root: container.decode(SessionRoot.self, forKey: .session))
        case .agentInProject:
            let nested = try container.nestedContainer(keyedBy: ProjectKeys.self, forKey: .agentInProject)
            self = try Self.agentInProject(
                agent: AgentKey(rawValue: nested.decode(String.self, forKey: .agent)),
                project: nested.decode(ProjectID.self, forKey: .project)
            )
        case .actor:
            self = try Self.actor(container.decode(ActorRef.self, forKey: .actor))
        case .everyone:
            guard try container.decode(Bool.self, forKey: .everyone) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .everyone,
                    in: container,
                    debugDescription: "Everyone is coded as {\"everyone\": true}."
                )
            }
            self = .everyone
        }
    }

    /// Encodes the subject under one key.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch kind {
        case let .session(root):
            try container.encode(root, forKey: .session)
        case let .agentInProject(agent, project):
            var nested = container.nestedContainer(keyedBy: ProjectKeys.self, forKey: .agentInProject)
            try nested.encode(agent.rawValue, forKey: .agent)
            try nested.encode(project, forKey: .project)
        case let .actor(actor):
            try container.encode(actor, forKey: .actor)
        case .everyone:
            try container.encode(true, forKey: .everyone)
        }
    }
}
