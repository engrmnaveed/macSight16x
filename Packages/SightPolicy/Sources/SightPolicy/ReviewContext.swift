// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What an action on the review queue is worked out from, besides the policy.
public struct ReviewContext: Sendable {
    /// When the person chose.
    public let moment: PolicyTime

    /// What the policy is compiled with: the knowledge base says what service a host belongs to, and the registry what
    /// scope an agent with none of its own starts on.
    public let compiler: PolicyCompiler

    /// What the entries on a group of destinations stand for.
    let expansion: CompilerExpansion

    /// The same with no name under a domain, while the public suffix list is not known; `nil` while it is.
    let namesOnly: CompilerExpansion?

    private let sessions: [SessionRoot: FlowSession]

    /// The preset each agent and bot of the registry starts on.
    private let presets: [ActorRef: PresetKey]

    /// Makes a context.
    ///
    /// - Parameter sessions: The sessions that still run, as the policy is compiled with them. Nothing is allowed for
    ///   any other (`docs/decisions.md` #74).
    public init(moment: PolicyTime, sessions: [FlowSession], compiler: PolicyCompiler) {
        self.moment = moment
        self.compiler = compiler
        expansion = CompilerExpansion(compiler)
        namesOnly = compiler.suffixes.refusal == nil ? nil : CompilerExpansion(compiler, namesOnly: true)
        self.sessions = Dictionary(sessions.map { ($0.root, $0) }) { first, _ in first }
        // An app has no scope unless the person gives it one.
        let entries = compiler.registry.entries.filter { $0.kind != .app }
        presets = Dictionary(entries.compactMap { entry in
            (try? ActorRef.agent(key: entry.key)).map { ($0, PresetKey(entry.defaultScope)) }
        }) { first, _ in first }
    }

    /// The sessions that still run.
    var live: Set<SessionRoot> {
        Set(sessions.keys)
    }

    /// A session as it is now, or `nil` if it no longer runs.
    func session(_ root: SessionRoot) -> FlowSession? {
        sessions[root]
    }

    /// The preset an actor with no scope at all is on, or `nil` for one that has none: an app, macOS, or an agent that
    /// is not in the registry.
    func preset(of actor: ActorRef) -> PresetKey? {
        presets[actor]
    }

    /// An actor as the next flow of it would be judged. A session's project may have been learned since its flow was
    /// seen, and the table goes by what is known now.
    func current(_ actor: FlowActor) -> FlowActor {
        guard case let .session(seen) = actor, let running = sessions[seen.root] else { return actor }
        return .session(running)
    }

    /// Whether a Never entry an action added to `policy` stands where a grant holds, for flows of the same actor. A
    /// grant for a session does if that session is judged by the scope the entry went into; one for the actor holds in
    /// every project, that one too.
    func reaches(_ addition: ScopeAddition, _ grant: Grant, in policy: Policy) -> Bool {
        switch grant.subject.kind {
        case let .actor(actor):
            return actor == addition.owner
        case let .session(root):
            guard let session = sessions[root], (try? ActorRef.agent(key: root.agent)) == addition.owner else {
                return false
            }
            let changed = policy.scope(of: addition.owner, in: addition.project)
            return changed != nil && changed?.id == policy.scope(of: addition.owner, in: session.scopeProject)?.id
        }
    }
}
