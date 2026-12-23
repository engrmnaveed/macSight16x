// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Whose limits a flow is held to (policy-engine §2, §8.2).
extension PolicyReading {
    /// Someone whose limits a flow is held to: its own actor, or a session its own was started inside.
    struct Member {
        let actor: ActorRef?
        let root: SessionRoot?

        /// The project the session works in, or `nil` if it is not known. An actor that is no session has none.
        var project: ProjectID?

        /// Whether the strictest of the agent's scopes holds, because the session's project or what lies around it is
        /// not all known.
        let isUnderEveryScope: Bool
    }

    /// A flow, with everyone whose limits it is held to.
    struct Flow {
        let destination: FlowDestination
        let own: Member

        /// The sessions its own was started inside, the outermost first, as `SessionChain` has them.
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
            return (Member(actor: actor.policyOwner, root: nil, isUnderEveryScope: false), [])
        }
        let around = session.chain.sessions.filter { $0 != session.root }.map { root in
            // The policy is not compiled with a session that is not in the context, so nobody can say where it works.
            context.session(root).map(member) ?? Member(
                actor: try? ActorRef.agent(key: root.agent), root: root, isUnderEveryScope: true
            )
        }
        return (member(session), around)
    }

    private func member(_ session: FlowSession) -> Member {
        let project = session.scopeProject
        return Member(
            actor: try? ActorRef.agent(key: session.root.agent),
            root: session.root,
            project: project,
            isUnderEveryScope: project == nil || !session.chain.isComplete || session.chain.leftOut > 0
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
            } else if let project {
                project == named ? .confirmed : nil
            } else {
                .unconfirmed
            }
        }
    }
}
