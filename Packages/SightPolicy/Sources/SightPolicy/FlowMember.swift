// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Someone whose limits a flow is held to: its own actor or, for an agent's session, one it was started inside
/// (`docs/decisions.md` #50 e).
struct FlowMember {
    /// A session, as the model and as the table name it.
    struct Session {
        let root: SessionRoot

        /// The session as records name it; `nil` where the table does not name its agent.
        let inTable: TableRoot?

        /// The project it works in.
        let project: Project

        /// Whether every session it was started inside is known.
        let boundsAreKnown: Bool
    }

    /// The project of a session. That it works in none is not among them: the table cannot say so (policy-engine §8.2).
    enum Project: Hashable {
        /// Nobody can say which, or whether there is one.
        case notKnown
        case known(UUID)
    }

    /// The actor, or `nil` where nothing can name it.
    let actor: ActorRef?

    /// The actor's place in the table, or `nil` where no record names it.
    let place: UInt32?

    /// The session, for an agent or a bot.
    let session: Session?

    /// Whether the actor is macOS on ground that something else could stand on. What is said of macOS then only
    /// tightens.
    let isDoubtful: Bool

    /// Whether the flow may be under any of the agent's scopes, because its project or the sessions around it are not
    /// all known. The strictest of them holds (policy-engine §8.2).
    var isUnderEveryScope: Bool {
        guard let session else { return false }
        return !session.boundsAreKnown || session.project == .notKnown
    }
}

extension TableReader {
    /// The flow's own actor first and then, for a session, each session it was started inside: those the flow's key
    /// lists and those the table's record of the session lists, each once. At most `SessionChain.limit` are in either.
    func members(of actor: FlowActor) -> [FlowMember] {
        guard case let .session(session) = actor else {
            let reference = actor.reference
            return [FlowMember(
                actor: reference,
                place: reference.flatMap(place(of:)),
                session: nil,
                isDoubtful: actor.isDoubtfulSystem
            )]
        }
        let (own, record) = member(session.root, in: session)
        var around: [SessionRoot] = []
        for root in session.chain.sessions + (record?.outer.map(sessionRoot) ?? [])
            where root != session.root && !around.contains(root)
        {
            around.append(root)
        }
        return [own] + around.map { member($0, in: nil).member }
    }

    /// The member a session is, from what the table's record says of it and, for the flow's own session, what the
    /// flow's key says. Where the two disagree, or the table has no record, the facts count as not known. So does the
    /// project where the record has none.
    private func member(_ root: SessionRoot, in key: FlowSession?) -> (member: FlowMember, record: TableSession?) {
        // The key was checked when the session was made, so this never fails.
        let actor = try? ActorRef.agent(key: root.agent)
        let place = actor.flatMap(place(of:))
        let inTable = place.map { TableRoot(agent: $0, process: root.process, rule: root.rule) }
        let record = inTable.flatMap(session)
        var project = record?.project.map(FlowMember.Project.known) ?? .notKnown
        if case let .known(given) = key?.project, project != .known(given.rawValue) {
            project = .notKnown
        }
        let chainIsWhole = key.map { $0.chain.isComplete && $0.chain.leftOut == 0 } ?? true
        let session = FlowMember.Session(
            root: root,
            inTable: inTable,
            project: project,
            boundsAreKnown: record.map { !$0.boundsNotFullyKnown } ?? false && chainIsWhole
        )
        return (FlowMember(actor: actor, place: place, session: session, isDoubtful: false), record)
    }

    /// A session as the model names it.
    private func sessionRoot(_ root: TableRoot) -> SessionRoot {
        // The decoder took the key only in the registry's form, which is plain ASCII.
        let key = String(bytes: pool.bytes(Int(actors[Int(root.agent)].first)), encoding: .utf8) ?? ""
        return SessionRoot(process: root.process, agent: AgentKey(rawValue: key), rule: root.rule)
    }
}

extension FlowActor {
    /// Whether this is macOS on weaker ground than an observed signature: it is then held to what is said of macOS, and
    /// let off nothing for being macOS.
    var isDoubtfulSystem: Bool {
        guard case let .system(strength) = self else { return false }
        return strength != .observed
    }
}
