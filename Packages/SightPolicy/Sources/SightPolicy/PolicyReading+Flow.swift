// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whose limits a flow is held to (policy-engine §2, §8.2).
extension PolicyReading {
    /// The project of a session.
    enum Project: Equatable {
        /// None, or none that is known: the agent's default scope is the one that holds.
        case none
        case known(ProjectID)
        /// The policy is not compiled with this session, so nobody can say.
        case notKnown
    }

    /// Someone whose limits a flow is held to: its own actor, or a session its own was started inside.
    struct Member {
        let actor: ActorRef?
        let root: SessionRoot?
        let project: Project

        /// Whether the strictest of the agent's scopes holds, because what lies around the session is not all known.
        let isUnderEveryScope: Bool
    }

    /// A flow, with everyone whose limits it is held to.
    struct Flow {
        let destination: FlowDestination
        let own: Member

        /// The sessions its own was started inside, the nearest first.
        let around: [Member]
    }

    /// A flow of an actor as it would be judged now.
    func flow(_ actor: FlowActor, to destination: FlowDestination) -> Flow {
        let (own, around) = members(of: actor)
        return Flow(destination: destination, own: own, around: around)
    }

    /// The pauses that stop every flow of an actor now: that of all agents first, then its own, then those of the
    /// sessions around it.
    func pauses(of actor: FlowActor) -> [ReviewPause] {
        let (own, around) = members(of: actor)
        var pauses: [ReviewPause] = policy.paused.allAgents && own.root != nil ? [.allAgents] : []
        for actor in ([own] + around).compactMap(\.actor) where policy.paused.actors.contains(actor) {
            pauses.append(.actor(actor))
        }
        return pauses.eachOnce()
    }

    private func members(of actor: FlowActor) -> (own: Member, around: [Member]) {
        guard case let .session(session) = context.current(actor) else {
            return (Member(actor: actor.policyOwner, root: nil, project: .none, isUnderEveryScope: false), [])
        }
        let around = session.chain.sessions.filter { $0 != session.root }.map { root in
            context.session(root).map(member) ?? Member(
                actor: try? ActorRef.agent(key: root.agent), root: root, project: .notKnown, isUnderEveryScope: true
            )
        }
        return (member(session), around)
    }

    private func member(_ session: FlowSession) -> Member {
        Member(
            actor: try? ActorRef.agent(key: session.root.agent),
            root: session.root,
            project: session.scopeProject.map(Project.known) ?? .none,
            isUnderEveryScope: !session.chain.isComplete || session.chain.leftOut > 0
        )
    }
}

extension Sequence where Element: Hashable {
    /// Each element once, where it came first.
    func eachOnce() -> [Element] {
        var given: Set<Element> = []
        return filter { given.insert($0).inserted }
    }
}

extension PolicyReading.Member {
    /// How surely a rule's subject covers this member, or `nil` if it does not.
    func isCovered(by subject: RuleSubject.Kind) -> MatchBasis? {
        switch subject {
        case .everyone: .confirmed
        case let .actor(named): named == actor ? .confirmed : nil
        case let .session(named): named == root ? .confirmed : nil
        case let .agentInProject(agent, named):
            if root == nil || (try? ActorRef.agent(key: agent)) != actor {
                nil
            } else if project == .notKnown {
                .unconfirmed
            } else {
                project == .known(named) ? .confirmed : nil
            }
        }
    }
}
