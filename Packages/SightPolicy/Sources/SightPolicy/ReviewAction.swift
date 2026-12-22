// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What the person can do about review items, for next time (policy-engine §9, `docs/decisions.md` #51 d).
public enum ReviewAction: String, Sendable, Codable, Hashable, CaseIterable {
    /// Put the destination in the actor's May reach list for the project.
    case addToScope
    /// Let the session reach the destination until it ends.
    case allowForSession
    /// Let the actor reach the destination for an hour.
    case allowForOneHour
    /// Put the destination in the actor's Never list for the project, and end the grants that would let it through
    /// there.
    case stop
}

/// What an action on the review queue is worked out from, besides the policy.
public struct ReviewContext: Sendable {
    /// When the person chose.
    public let moment: PolicyTime

    /// What the policy is compiled with, which says what service a host is on.
    public let compiler: PolicyCompiler

    /// The preset each actor with no scope at all starts on. One not listed starts on Custom.
    public let presets: [ActorRef: PresetKey]

    /// The project of each session that runs, or `nil` for one whose project is not known.
    private let projects: [SessionRoot: ProjectID?]

    /// Makes a context.
    ///
    /// - Parameter sessions: The sessions that still run, as the policy is compiled with them. Nothing is allowed for
    ///   any other (`docs/decisions.md` #74).
    public init(
        moment: PolicyTime,
        sessions: [FlowSession],
        compiler: PolicyCompiler,
        presets: [ActorRef: PresetKey]
    ) {
        self.moment = moment
        self.compiler = compiler
        self.presets = presets
        projects = Dictionary(sessions.map { ($0.root, $0.scopeProject) }) { first, _ in first }
    }

    /// The sessions that still run.
    public var live: Set<SessionRoot> {
        Set(projects.keys)
    }

    /// Whether a Never entry an action added to `policy` stands where a grant holds, for flows of the same actor. A
    /// grant for a session does if that session is judged by the scope the entry went into; one for the actor holds in
    /// every project, that one too.
    func reaches(_ addition: ScopeAddition, _ grant: Grant, in policy: Policy) -> Bool {
        switch grant.subject.kind {
        case let .actor(actor):
            return actor == addition.owner
        case let .session(root):
            guard let project = projects[root], (try? ActorRef.agent(key: root.agent)) == addition.owner else {
                return false
            }
            let changed = policy.scope(of: addition.owner, in: addition.project)
            return changed != nil && changed?.id == policy.scope(of: addition.owner, in: project)?.id
        }
    }
}

extension ReviewItem {
    /// How long "Allow for one hour" lasts, in microseconds.
    static let oneHour: Int64 = 60 * 60 * PolicyTime.microsecondsPerSecond

    /// The change an action makes for this item, or `nil` if the policy cannot say it.
    func change(_ action: ReviewAction, _ context: ReviewContext, newID: () -> UUID) -> PolicyChange? {
        guard let reach = record.reach else { return nil }
        switch action {
        case .addToScope:
            return reach.mayReach == nil ? nil : addition(to: .mayReach, reach, context, newID)
        case .stop:
            return reach.never == nil ? nil : addition(to: .never, reach, context, newID)
        case .allowForSession:
            guard let root = reach.session?.root, let destination = reach.sessionGrant else { return nil }
            let id = GrantID(rawValue: newID())
            return (try? Grant.forSession(id: id, root: root, destination: destination, issued: context.moment))
                .map(PolicyChange.grant)
        case .allowForOneHour:
            guard let owner = reach.owner, let destination = reach.actorGrant else { return nil }
            let grant = try? Grant(
                id: GrantID(rawValue: newID()), subject: .actor(owner), destination: destination, kind: .untilTime,
                issued: context.moment, expires: context.moment.adding(microseconds: Self.oneHour)
            )
            return grant.map(PolicyChange.grant)
        }
    }

    /// The entry the line's words name: the service where it shows one, else the host or the address.
    private func addition(
        to list: ScopeList,
        _ reach: HoldReach,
        _ context: ReviewContext,
        _ newID: () -> UUID
    ) -> PolicyChange? {
        guard let owner = reach.owner, let entry = reach.target.entry(with: context.compiler) else { return nil }
        return .addition(ScopeAddition(
            owner: owner,
            project: reach.project,
            list: list,
            entry: entry,
            newScope: ScopeID(rawValue: newID()),
            startingFrom: context.presets[owner] ?? .custom
        ))
    }

    /// The change as the filter's memory of Keep stopped knows it, by the host and not by its service.
    func byHost(_ change: PolicyChange) -> PolicyChange {
        guard case let .addition(addition) = change, let entry = record.reach?.target.entry else { return change }
        return .addition(ScopeAddition(
            owner: addition.owner,
            project: addition.project,
            list: addition.list,
            entry: entry,
            newScope: addition.newScope,
            startingFrom: addition.startingFrom
        ))
    }

    /// Whether a grant's destination is this item's, or another host of the service its line shows. A Never entry
    /// stands against such a grant only once the grant has ended, since grants are read first.
    func isReached(by grant: Grant, with compiler: PolicyCompiler) -> Bool {
        guard let destination = record.place.destination else { return false }
        if grant.matches(destination) {
            return true
        }
        guard case let .host(name) = grant.destination, let service = record.reach?.target.service(with: compiler),
              let match = compiler.classes.match(name.host)
        else { return false }
        return match.service.key == service && !match.isShared
    }
}
