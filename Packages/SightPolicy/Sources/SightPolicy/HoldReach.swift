// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What a grant or a scope entry could do for flows like a held one: whether each would change the next answer.
///
/// The hold prompt offers a choice, and a review item offers an action, only if it would (policy-engine §6).
struct HoldReach: Sendable, Equatable {
    /// The actor as the policy names it, or `nil` if it cannot: a program with no signature of its own, or macOS on an
    /// attribution that is in doubt.
    let owner: ActorRef?

    /// The agent's or bot's session, or `nil` for any other actor.
    let session: FlowSession?

    /// The destination.
    let target: HoldTarget

    /// Why the flow got its verdict.
    let reason: ReasonCode

    init(actor: FlowActor, destination: FlowDestination, reason: ReasonCode) {
        owner = actor.policyOwner
        session = if case let .session(session) = actor {
            session
        } else {
            nil
        }
        target = HoldTarget(destination)
        self.reason = reason
    }

    /// The project whose scope is meant, or `nil` for the actor's default scope. An app has no project, and a session
    /// whose project is not known has only the agent's default scope.
    var project: ProjectID? {
        session?.scopeProject
    }

    /// The destination of a grant for the session, or `nil` if there is no session or a grant cannot cover it. A live
    /// grant answers every hold: one from a rule, from Always ask or from the score, confirmed or only a floor.
    var sessionGrant: Grant.Destination? {
        session == nil ? nil : target.grantDestination
    }

    /// The destination of a grant for the actor until a time, or `nil` if the policy cannot name the one or cover the
    /// other. Only a grant that names the session stands against an enclosing session's limits (`docs/decisions.md`
    /// #50 e).
    var actorGrant: Grant.Destination? {
        owner == nil || reason == .outerSession ? nil : target.grantDestination
    }

    /// The May reach entry that would let such flows through, or `nil` if none would. May reach is read last of the
    /// scope's lists and after the rules, and an enclosing session's limits stand whatever this scope says.
    var mayReach: ScopeEntry? {
        guard owner != nil else { return nil }
        return switch reason {
        case .inScopeNew, .scored, .onNewFloor, .noScope, .lockdown: target.entry
        case .rule, .alwaysAsk, .never, .outerSession: nil
        // A pause comes before any scope, and the others let the flow through already.
        case .pausedActor, .pausedAllAgents, .grant, .watch, .inScope: nil
        }
    }

    /// The Never entry that would stop such flows, or `nil` if none would. Never is read before the other lists, and
    /// after the rules: a flow the person's own rule holds is held whatever a scope says.
    var never: ScopeEntry? {
        owner == nil || reason == .rule ? nil : target.entry
    }

    /// Whether a May reach entry for the other's flows, in the scope of its actor and project, is one for these too.
    func sharesEntry(with other: HoldReach) -> Bool {
        guard let entry = target.entry else { return false }
        return entry == other.target.entry && owner == other.owner && project == other.project
    }

    /// Whether a change the person made lets such flows through: a grant for this session or this actor, or a May
    /// reach entry for this actor and project, that names this very destination.
    func isAllowed(by change: PolicyChange) -> Bool {
        switch change {
        case let .grant(grant):
            guard let destination = target.grantDestination, destination == grant.destination else { return false }
            return switch grant.subject.kind {
            case let .session(root): session?.root == root
            case let .actor(actor): owner == actor
            }
        case let .addition(addition):
            guard let entry = target.entry else { return false }
            return addition.list == .mayReach && addition.entry == entry && addition.owner == owner
                && addition.project == project
        }
    }
}

extension FlowSession {
    /// The project whose scope the session is judged by, or `nil` for the agent's default scope, which is all a
    /// session whose project is not known has.
    var scopeProject: ProjectID? {
        if case let .known(project) = project {
            project
        } else {
            nil
        }
    }
}

extension FlowActor {
    /// The actor as a scope, a grant or a pause names it, or `nil` if it cannot be named: a program with no signature
    /// of its own, or macOS on an attribution that is in doubt.
    var policyOwner: ActorRef? {
        switch self {
        case let .session(session): try? ActorRef.agent(key: session.root.agent)
        case let .app(signature), let .possibleAgent(signature): signature.map { ActorRef.app(signature: $0) }
        case .system(.observed): .system
        case .system, .program, .notKnown: nil
        }
    }
}
