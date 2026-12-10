// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Whose flows a rule covers, from the narrowest to the widest (policy-engine §2).
public enum RuleSubject: Sendable, Hashable, Codable {
    /// One session of an agent.
    case session(root: SessionRoot)
    /// An agent's sessions in one project. Only an agent's sessions have a project.
    case agentInProject(agent: AgentKey, project: ProjectID)
    /// Every flow of one actor.
    case actor(ActorRef)
    /// Every flow.
    case everyone

    /// How narrow the subject is, for ordering rules: 0 for a session, 1 for an agent in a project, 2 for an actor,
    /// 3 for everyone.
    public var specificity: Int {
        switch self {
        case .session: 0
        case .agentInProject: 1
        case .actor: 2
        case .everyone: 3
        }
    }

    /// The agent the subject names, whose model provider and connected services a rule's destination means.
    public var agent: AgentKey? {
        switch self {
        case let .session(root): root.agent
        case let .agentInProject(agent, _): agent
        case let .actor(actor): actor.agent
        case .everyone: nil
        }
    }

    /// Compares agent keys byte for byte.
    public static func == (lhs: RuleSubject, rhs: RuleSubject) -> Bool {
        switch (lhs, rhs) {
        case let (.session(left), .session(right)):
            left.process == right.process && left.rule == right.rule
                && PolicyText.same(left.agent.rawValue, right.agent.rawValue)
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

    /// Hashes the case and its bytes.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(specificity)
        switch self {
        case let .session(root):
            hasher.combine(root.process)
            hasher.combine(root.rule)
            PolicyText.hash(root.agent.rawValue, into: &hasher)
        case let .agentInProject(agent, project):
            PolicyText.hash(agent.rawValue, into: &hasher)
            hasher.combine(project)
        case let .actor(actor):
            hasher.combine(actor)
        case .everyone:
            break
        }
    }
}
